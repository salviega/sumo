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
import { mnemonicToAccount } from "viem/accounts";
import { anvil, unichainSepolia } from "viem/chains";

import {
  demoArbitrageurAbi,
  getDeployment,
  mockUsdcAbi,
  sumoDemoFactoryAbi,
  sumoHookAbi,
  sumoSwapRouterAbi,
} from "./artifacts.js";
import { demoScript, type Step } from "./guion.js";
import { toSqrtPriceX96 } from "./math.js";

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
  const wallet = (index: number) =>
    createWalletClient({ chain, transport, account: mnemonicToAccount(mnemonic, { addressIndex: index }) });
  const informed = wallet(INFORMED_INDEX);
  const noise = wallet(NOISE_INDEX);
  const keeper = wallet(KEEPER_INDEX);

  const question = await publicClient.readContract({
    address: deployment.factory,
    abi: sumoDemoFactoryAbi,
    functionName: "question",
    args: [questionId],
  });
  const market = question.market;
  const [sumoYes, sumoNo] = await publicClient.readContract({
    address: deployment.hook,
    abi: sumoHookAbi,
    functionName: "poolKeys",
    args: [market],
  });
  const keys: Record<Pair, { yes: PoolKey; no: PoolKey }> = {
    sumo: { yes: sumoYes, no: sumoNo },
    plain: { yes: question.plainYesKey, no: question.plainNoKey },
  };

  async function send(hash: Promise<Hash>): Promise<Hash> {
    const sent = await hash;
    const receipt = await publicClient.waitForTransactionReceipt({ hash: sent });
    if (receipt.status !== "success") throw new Error(`Transaction ${sent} reverted`);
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
      }),
    );
    await send(
      bot.writeContract({
        address: deployment.usdc,
        abi: mockUsdcAbi,
        functionName: "approve",
        args: [deployment.router, maxUint256],
      }),
    );
  }

  async function prices(pair: Pair): Promise<{ pYes: bigint; pNo: bigint }> {
    if (pair === "sumo") {
      return publicClient.readContract({
        address: deployment.hook,
        abi: sumoHookAbi,
        functionName: "pairState",
        args: [market],
      });
    }
    return publicClient.readContract({
      address: deployment.factory,
      abi: sumoDemoFactoryAbi,
      functionName: "plainState",
      args: [questionId],
    });
  }

  async function arbitrage(index: number, pair: Pair) {
    const { result, request } = await publicClient.simulateContract({
      account: keeper.account,
      address: deployment.arbitrageur,
      abi: demoArbitrageurAbi,
      functionName: "arb",
      args: [keys[pair].yes, keys[pair].no, market],
    });
    if (result === 0n) {
      onEvent({ type: "arbitrage", index, pair, gained: 0n });
      return;
    }
    const hash = await send(keeper.writeContract(request));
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
    const sumo = await publicClient.readContract({
      address: deployment.hook,
      abi: sumoHookAbi,
      functionName: "pairState",
      args: [market],
    });
    const plain = await publicClient.readContract({
      address: deployment.factory,
      abi: sumoDemoFactoryAbi,
      functionName: "plainState",
      args: [questionId],
    });
    const taken = async (pair: Pair) => {
      const pairId = await publicClient.readContract({
        address: deployment.arbitrageur,
        abi: demoArbitrageurAbi,
        functionName: "pairId",
        args: [keys[pair].yes, keys[pair].no],
      });
      return publicClient.readContract({
        address: deployment.arbitrageur,
        abi: demoArbitrageurAbi,
        functionName: "profit",
        args: [pairId],
      });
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
