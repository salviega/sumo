import {
  createPublicClient,
  createWalletClient,
  http,
  maxUint256,
  type Address,
  type Chain,
  type Hash,
  type PublicClient,
} from "viem";
import { mnemonicToAccount, nonceManager } from "viem/accounts";
import { anvil, unichainSepolia } from "viem/chains";

import {
  demoArbitrageurAbi,
  getDeployment,
  mockUsdcAbi,
  sumoDemoFactoryAbi,
  sumoHookAbi,
  sumoSwapRouterAbi,
} from "./artifacts";
import { demoScript, type Step } from "./guion";
import { toSqrtPriceX96 } from "./math";

/** Anvil's well-known test mnemonic: local only, never funded anywhere real. */
export const ANVIL_MNEMONIC = "test test test test test test test test test test test junk";

// Account 0 deploys and account 1 is the presenter; the bots use 2, 3 and 4.
const INFORMED_INDEX = 2;
const NOISE_INDEX = 3;
const KEEPER_INDEX = 4;

export type Pair = "sumo" | "plain";

export type DemoEvent =
  | { type: "setup" }
  | { type: "trade"; index: number; step: Step; pair: Pair; hash: Hash }
  | { type: "skip"; index: number; step: Step; pair: Pair; reason: string }
  | { type: "arbitrage"; index: number; pair: Pair; gained: bigint; hash?: Hash }
  | { type: "done"; summary: DemoSummary };

export type DemoSummary = {
  sumo: { pYes: bigint; pNo: bigint; value: bigint; ifYes: bigint; taken: bigint };
  plain: { pYes: bigint; pNo: bigint; value: bigint; ifYes: bigint; taken: bigint };
};

export type RunOptions = {
  chainId: number;
  rpcUrl: string;
  questionId: bigint;
  mnemonic?: string;
  /** Pause after each step so the presenter can talk. */
  stepDelayMs?: number;
  onEvent?: (event: DemoEvent) => void;
};

type PoolKey = {
  currency0: Address;
  currency1: Address;
  fee: number;
  tickSpacing: number;
  hooks: Address;
};

// Fixed gas limits instead of estimates: an estimate made on a node that
// hasn't seen our previous trade can come out too low (a SUMO swap also pays
// for the rebalance; an arbitrage pays for its search and four swaps).
const GAS = { token: 120_000n, swap: 1_500_000n, arbitrage: 2_500_000n } as const;

const chains: Record<number, Chain> = { [anvil.id]: anvil, [unichainSepolia.id]: unichainSepolia };

export async function runDemo(options: RunOptions): Promise<DemoSummary> {
  const { chainId, rpcUrl, questionId, stepDelayMs = 0, onEvent = () => {} } = options;
  const chain = chains[chainId];
  if (!chain) throw new Error(`Unsupported chain ${chainId}`);
  const deployment = getDeployment(chainId);
  const transport = http(rpcUrl);
  // Blocks are 1s on Anvil and Unichain; viem polls every 4s by default.
  const publicClient = createPublicClient({ chain, transport, pollingInterval: 250 }) as PublicClient;
  const mnemonic = options.mnemonic ?? ANVIL_MNEMONIC;
  // Public RPCs sit behind load balancers whose nodes can lag a block, so
  // each bot counts its own nonces instead of asking for them every time.
  const wallet = (index: number) =>
    createWalletClient({
      chain,
      transport,
      account: { ...mnemonicToAccount(mnemonic, { addressIndex: index }), nonceManager },
    });
  const informed = wallet(INFORMED_INDEX);
  const noise = wallet(NOISE_INDEX);
  const keeper = wallet(KEEPER_INDEX);

  // A node that hasn't reached the block we ask for answers "not found": ask again.
  async function fresh<T>(read: () => Promise<T>): Promise<T> {
    for (let attempt = 0; ; attempt++) {
      try {
        return await read();
      } catch (error) {
        const lagging = /not found|unknown block|header not found/i.test(String(error));
        if (!lagging || attempt >= 40) throw error;
        await new Promise((resolve) => setTimeout(resolve, 250));
      }
    }
  }
  const question = await fresh(() => publicClient.readContract({
    address: deployment.factory,
    abi: sumoDemoFactoryAbi,
    functionName: "question",
    args: [questionId],
  }));
  const market = question.market;
  const [sumoYes, sumoNo] = await fresh(() => publicClient.readContract({
    address: deployment.hook,
    abi: sumoHookAbi,
    functionName: "poolKeys",
    args: [market],
  }));
  const keys: Record<Pair, { yes: PoolKey; no: PoolKey }> = {
    sumo: { yes: sumoYes, no: sumoNo },
    plain: { yes: question.plainYesKey, no: question.plainNoKey },
  };

  // Reads and simulations are pinned to the block of the last receipt, so a
  // lagging RPC node can never show the state from before our own trade.
  let lastBlock: bigint | undefined;
  async function send(hash: Promise<Hash>): Promise<Hash> {
    const sent = await hash;
    const receipt = await publicClient.waitForTransactionReceipt({ hash: sent });
    if (receipt.status !== "success") throw new Error(`Transaction ${sent} reverted`);
    lastBlock = receipt.blockNumber;
    return sent;
  }

  // Each trading bot mints its own test USDC and lets the router spend it.
  onEvent({ type: "setup" });
  for (const bot of [informed, noise]) {
    await send(
      bot.writeContract({
        address: deployment.usdc,
        abi: mockUsdcAbi,
        functionName: "mint",
        args: [bot.account.address, 1_000_000n * 1_000_000n],
        gas: GAS.token,
      }),
    );
    await send(
      bot.writeContract({
        address: deployment.usdc,
        abi: mockUsdcAbi,
        functionName: "approve",
        args: [deployment.router, maxUint256],
        gas: GAS.token,
      }),
    );
  }

  async function prices(pair: Pair): Promise<{ pYes: bigint; pNo: bigint }> {
    if (pair === "sumo") {
      return fresh(() => publicClient.readContract({
        address: deployment.hook,
        abi: sumoHookAbi,
        functionName: "pairState",
        args: [market],
        blockNumber: lastBlock,
      }));
    }
    return fresh(() => publicClient.readContract({
      address: deployment.factory,
      abi: sumoDemoFactoryAbi,
      functionName: "plainState",
      args: [questionId],
      blockNumber: lastBlock,
    }));
  }

  async function arbitrage(index: number, pair: Pair) {
    const { result, request } = await fresh(() => publicClient.simulateContract({
      account: keeper.account,
      address: deployment.arbitrageur,
      abi: demoArbitrageurAbi,
      functionName: "arb",
      args: [keys[pair].yes, keys[pair].no, market],
      blockNumber: lastBlock,
    }));
    if (result === 0n) {
      onEvent({ type: "arbitrage", index, pair, gained: 0n });
      return;
    }
    const hash = await send(keeper.writeContract({ ...request, gas: GAS.arbitrage }));
    onEvent({ type: "arbitrage", index, pair, gained: result, hash });
  }

  for (const [index, step] of demoScript.entries()) {
    const bot = step.phase === "news" ? informed : noise;
    for (const pair of ["sumo", "plain"] as const) {
      const key = keys[pair][step.side];
      const outcomeIsToken0 = key.currency1.toLowerCase() === deployment.usdc.toLowerCase();
      const current = await prices(pair);
      const price = step.side === "yes" ? current.pYes : current.pNo;
      if (price >= step.limitPrice) {
        onEvent({ type: "skip", index, step, pair, reason: "price already at the limit" });
        continue;
      }
      const hash = await send(
        bot.writeContract({
          address: deployment.router,
          abi: sumoSwapRouterAbi,
          functionName: "swapExactIn",
          args: [key, !outcomeIsToken0, step.usdcIn, 0n, toSqrtPriceX96(step.limitPrice, outcomeIsToken0)],
          gas: GAS.swap,
        }),
      );
      onEvent({ type: "trade", index, step, pair, hash });
    }
    await arbitrage(index, "sumo");
    await arbitrage(index, "plain");
    if (stepDelayMs > 0) await new Promise((resolve) => setTimeout(resolve, stepDelayMs));
  }

  const summary = await summarize();
  onEvent({ type: "done", summary });
  return summary;

  async function summarize(): Promise<DemoSummary> {
    const sumo = await fresh(() => publicClient.readContract({
      address: deployment.hook,
      abi: sumoHookAbi,
      functionName: "pairState",
      args: [market],
      blockNumber: lastBlock,
    }));
    const plain = await fresh(() => publicClient.readContract({
      address: deployment.factory,
      abi: sumoDemoFactoryAbi,
      functionName: "plainState",
      args: [questionId],
      blockNumber: lastBlock,
    }));
    const taken = async (pair: Pair) => {
      const pairId = await fresh(() => publicClient.readContract({
        address: deployment.arbitrageur,
        abi: demoArbitrageurAbi,
        functionName: "pairId",
        args: [keys[pair].yes, keys[pair].no],
        blockNumber: lastBlock,
      }));
      return fresh(() => publicClient.readContract({
        address: deployment.arbitrageur,
        abi: demoArbitrageurAbi,
        functionName: "profit",
        args: [pairId],
        blockNumber: lastBlock,
      }));
    };
    return {
      sumo: { pYes: sumo.pYes, pNo: sumo.pNo, value: sumo.value, ifYes: sumo.usdc + sumo.yes, taken: await taken("sumo") },
      plain: {
        pYes: plain.pYes,
        pNo: plain.pNo,
        value: plain.value,
        ifYes: plain.usdc + plain.yes,
        taken: await taken("plain"),
      },
    };
  }
}
