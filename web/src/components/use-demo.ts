"use client";

import { useQuery } from "@tanstack/react-query";
import { encodeAbiParameters, keccak256, type Address, type Hex } from "viem";
import { usePublicClient, useReadContract, useReadContracts } from "wagmi";

import {
  demoArbitrageurAbi,
  poolManagerAbi,
  sumoDemoFactoryAbi,
  sumoHookAbi,
} from "bots/artifacts";
import { chainId, deployment } from "@/lib/chain";

export type PoolKey = {
  currency0: Address;
  currency1: Address;
  fee: number;
  tickSpacing: number;
  hooks: Address;
};

export type PairName = "sumo" | "plain";

export type PairView = {
  pYes: bigint;
  pNo: bigint;
  /** Taken by the arbitrage bot from this pair's LPs. */
  taken: bigint;
  /** What the LP holds if YES resolves: every YES pays 1 USDC. */
  ifYes: bigint;
  ifNo: bigint;
  /** Valued at this pair's own prices. */
  value: bigint;
};

export type FeedItem =
  | { kind: "trade"; key: string; block: bigint; pair: PairName; side: "YES" | "NO"; usdcIn: bigint; received: bigint; hash: Hex }
  | { kind: "arbitrage"; key: string; block: bigint; pair: PairName; profit: bigint; hash: Hex };

type Feed = { items: FeedItem[]; createdBlock: bigint | undefined };

/** One point of the LP value chart: both pairs at the end of a block. */
export type HistoryPoint = {
  block: bigint;
  label?: "Seed" | "News";
  /** LP value if YES resolves (USDC, 6 decimals). */
  sumo: bigint;
  plain: bigint;
};

const REFRESH_MS = 1_000;
/** The largest eth_getLogs range public Unichain RPCs accept. */
const LOG_RANGE = 1_000n;

export function poolId(key: PoolKey): Hex {
  return keccak256(
    encodeAbiParameters(
      [{ type: "address" }, { type: "address" }, { type: "uint24" }, { type: "int24" }, { type: "address" }],
      [key.currency0, key.currency1, key.fee, key.tickSpacing, key.hooks],
    ),
  );
}

export function useQuestionCount() {
  return useReadContract({
    chainId,
    address: deployment.factory,
    abi: sumoDemoFactoryAbi,
    functionName: "questionCount",
    query: { refetchInterval: REFRESH_MS },
  });
}

/** Everything the scoreboard shows for one question, read on-chain. */
export function useDemo(questionId: bigint | undefined) {
  const enabled = questionId !== undefined;
  const question = useReadContract({
    chainId,
    address: deployment.factory,
    abi: sumoDemoFactoryAbi,
    functionName: "question",
    args: enabled ? [questionId] : undefined,
    query: { enabled },
  });
  const market = question.data?.market;

  const sumoKeys = useReadContract({
    chainId,
    address: deployment.hook,
    abi: sumoHookAbi,
    functionName: "poolKeys",
    args: market ? [market] : undefined,
    query: { enabled: Boolean(market) },
  });

  const keys =
    question.data && sumoKeys.data
      ? {
          sumo: { yes: sumoKeys.data[0], no: sumoKeys.data[1] },
          plain: { yes: question.data.plainYesKey, no: question.data.plainNoKey },
        }
      : undefined;
  const pairIds = keys
    ? {
        sumo: pairId(keys.sumo.yes, keys.sumo.no),
        plain: pairId(keys.plain.yes, keys.plain.no),
      }
    : undefined;

  const live = useReadContracts({
    allowFailure: false,
    contracts:
      market && pairIds && questionId !== undefined
        ? ([
            { chainId, address: deployment.hook, abi: sumoHookAbi, functionName: "pairState", args: [market] },
            { chainId, address: deployment.factory, abi: sumoDemoFactoryAbi, functionName: "plainState", args: [questionId] },
            { chainId, address: deployment.arbitrageur, abi: demoArbitrageurAbi, functionName: "profit", args: [pairIds.sumo] },
            { chainId, address: deployment.arbitrageur, abi: demoArbitrageurAbi, functionName: "profit", args: [pairIds.plain] },
          ] as const)
        : undefined,
    query: { enabled: Boolean(market && pairIds), refetchInterval: REFRESH_MS },
  });

  const feed = useFeed(questionId, keys, pairIds);

  let pairs: Record<PairName, PairView> | undefined;
  if (live.data) {
    const [sumo, plain, takenSumo, takenPlain] = live.data;
    pairs = {
      sumo: {
        pYes: sumo.pYes,
        pNo: sumo.pNo,
        taken: takenSumo,
        ifYes: sumo.usdc + sumo.yes,
        ifNo: sumo.usdc + sumo.no,
        value: sumo.value,
      },
      plain: {
        pYes: plain.pYes,
        pNo: plain.pNo,
        taken: takenPlain,
        ifYes: plain.usdc + plain.yes,
        ifNo: plain.usdc + plain.no,
        value: plain.value,
      },
    };
  }

  return {
    question: question.data,
    sumoState: live.data?.[0],
    pairs,
    keys,
    feed: feed.data?.items ?? [],
    history: useHistory(questionId, market, feed.data),
    isLoading: question.isLoading || sumoKeys.isLoading || live.isLoading,
    error: question.error ?? sumoKeys.error ?? live.error,
    updatedAt: live.dataUpdatedAt,
  };
}

function pairId(yes: PoolKey, no: PoolKey): Hex {
  return keccak256(encodeAbiParameters([{ type: "bytes32" }, { type: "bytes32" }], [poolId(yes), poolId(no)]));
}

/** Trades by the bots (through the router) and arbitrage on both pairs. */
function useFeed(
  questionId: bigint | undefined,
  keys: Record<PairName, { yes: PoolKey; no: PoolKey }> | undefined,
  pairIds: Record<PairName, Hex> | undefined,
) {
  const client = usePublicClient({ chainId });
  return useQuery({
    queryKey: ["feed", chainId, questionId?.toString()],
    enabled: Boolean(client && keys && pairIds && questionId !== undefined),
    refetchInterval: REFRESH_MS,
    queryFn: async (): Promise<Feed> => {
      if (!client || !keys || !pairIds || questionId === undefined) return { items: [], createdBlock: undefined };
      const latest = await client.getBlockNumber();
      const startBlock = BigInt(deployment.startBlock);

      // Public RPCs cap eth_getLogs at 1,000 blocks. Find the question's
      // creation walking back from the latest block, then read in windows.
      let fromBlock = startBlock;
      let createdBlock: bigint | undefined;
      for (let to = latest; to >= startBlock; to -= LOG_RANGE) {
        const from = to - LOG_RANGE + 1n > startBlock ? to - LOG_RANGE + 1n : startBlock;
        const created = await client.getContractEvents({
          address: deployment.factory,
          abi: sumoDemoFactoryAbi,
          eventName: "QuestionCreated",
          args: { id: questionId },
          fromBlock: from,
          toBlock: to,
        });
        if (created[0]) {
          fromBlock = created[0].blockNumber;
          createdBlock = fromBlock;
          break;
        }
      }

      const pools = new Map<string, { pair: PairName; side: "YES" | "NO"; outcomeIsToken0: boolean }>();
      for (const pair of ["sumo", "plain"] as const) {
        for (const side of ["yes", "no"] as const) {
          const key = keys[pair][side];
          pools.set(poolId(key), {
            pair,
            side: side === "yes" ? "YES" : "NO",
            outcomeIsToken0: key.currency1.toLowerCase() === deployment.usdc.toLowerCase(),
          });
        }
      }

      const swaps = [];
      const arbitrages = [];
      for (let from = fromBlock; from <= latest; from += LOG_RANGE) {
        const to = from + LOG_RANGE - 1n < latest ? from + LOG_RANGE - 1n : latest;
        const [swapWindow, arbitrageWindow] = await Promise.all([
          client.getContractEvents({
            address: deployment.poolManager,
            abi: poolManagerAbi,
            eventName: "Swap",
            args: { id: [...pools.keys()] as Hex[], sender: deployment.router },
            fromBlock: from,
            toBlock: to,
          }),
          client.getContractEvents({
            address: deployment.arbitrageur,
            abi: demoArbitrageurAbi,
            eventName: "Arbitraged",
            args: { pairId: [pairIds.sumo, pairIds.plain] },
            fromBlock: from,
            toBlock: to,
          }),
        ]);
        swaps.push(...swapWindow);
        arbitrages.push(...arbitrageWindow);
      }

      const items: FeedItem[] = [];
      for (const log of swaps) {
        const pool = pools.get(log.args.id!);
        if (!pool) continue;
        // Swap amounts are the swapper's deltas: negative is what it paid.
        const outcomeDelta = pool.outcomeIsToken0 ? log.args.amount0! : log.args.amount1!;
        const usdcDelta = pool.outcomeIsToken0 ? log.args.amount1! : log.args.amount0!;
        if (usdcDelta >= 0n) continue;
        items.push({
          kind: "trade",
          key: `${log.transactionHash}-${log.logIndex}`,
          block: log.blockNumber,
          pair: pool.pair,
          side: pool.side,
          usdcIn: -usdcDelta,
          received: outcomeDelta,
          hash: log.transactionHash,
        });
      }
      for (const log of arbitrages) {
        items.push({
          kind: "arbitrage",
          key: `${log.transactionHash}-${log.logIndex}`,
          block: log.blockNumber,
          pair: log.args.pairId === pairIds.sumo ? "sumo" : "plain",
          profit: log.args.profit!,
          hash: log.transactionHash,
        });
      }
      items.sort((a, b) => (a.block === b.block ? 0 : a.block > b.block ? -1 : 1));
      return { items, createdBlock };
    },
  });
}

export function useRunStatus(questionId: bigint | undefined) {
  return useQuery({
    queryKey: ["run", chainId, questionId?.toString()],
    enabled: questionId !== undefined,
    refetchInterval: 1_500,
    queryFn: async (): Promise<"running" | "done" | "failed" | "unknown"> => {
      const response = await fetch(`/api/demo/start?questionId=${questionId}`);
      const body = (await response.json()) as { status?: "running" | "done" | "failed" | "unknown" };
      return body.status ?? "unknown";
    },
  });
}

// Past blocks never change, so each one is read once per page load.
const historyCache = new Map<string, { sumo: bigint; plain: bigint }>();

/** LP value if YES resolves, for both pairs, at the question's creation and
 * after every block with a bot trade or an arbitrage. Read on-chain. */
function useHistory(questionId: bigint | undefined, market: Address | undefined, feed: Feed | undefined) {
  const client = usePublicClient({ chainId });
  const blocks = feed?.createdBlock !== undefined
    ? [...new Set([feed.createdBlock, ...feed.items.map((item) => item.block)])].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0))
    : [];
  const newsBlock = feed?.items.find((item) => item.kind === "trade" && item.pair === "sumo" && item.usdcIn > 1_000_000_000n)?.block;

  const query = useQuery({
    queryKey: ["history", chainId, questionId?.toString(), blocks.map(String).join(",")],
    enabled: Boolean(client && market && questionId !== undefined && blocks.length > 0),
    queryFn: async (): Promise<HistoryPoint[]> => {
      if (!client || !market || questionId === undefined) return [];
      return Promise.all(
        blocks.map(async (block) => {
          const key = `${chainId}:${questionId}:${block}`;
          let values = historyCache.get(key);
          if (!values) {
            const [sumo, plain] = await Promise.all([
              client.readContract({ address: deployment.hook, abi: sumoHookAbi, functionName: "pairState", args: [market], blockNumber: block }),
              client.readContract({ address: deployment.factory, abi: sumoDemoFactoryAbi, functionName: "plainState", args: [questionId], blockNumber: block }),
            ]);
            values = { sumo: sumo.usdc + sumo.yes, plain: plain.usdc + plain.yes };
            historyCache.set(key, values);
          }
          const label = block === feed?.createdBlock ? ("Seed" as const) : block === newsBlock ? ("News" as const) : undefined;
          return { block, label, ...values };
        }),
      );
    },
  });
  return query.data ?? [];
}
