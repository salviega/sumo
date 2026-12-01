"use client";

import { useQuery } from "@tanstack/react-query";
import { encodeAbiParameters, keccak256, type Address, type Hex } from "viem";
import { usePublicClient, useReadContract, useReadContracts } from "wagmi";

import {
  demoArbitrageurAbi,
  mockBinaryMarketAbi,
  poolManagerAbi,
  sumoDemoFactoryAbi,
  sumoHookAbi,
} from "bots/artifacts";
import { chainId, deployment, isLocal } from "@/lib/chain";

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
/** Logs are heavier than reads: refresh the feed less often. */
const FEED_REFRESH_MS = 3_000;
/** Blocks behind the head after which a window is treated as final. */
const FINALITY_MARGIN = 20n;

/** Blocks scanned past the estimated close, for arbitrage right after it. */
const CLOSE_MARGIN = 300n;
/** How far before the close the question's creation is looked for. */
const MAX_SEARCH = 10_000n;

const createdBlockCache = new Map<string, bigint>();
const closeBlockCache = new Map<string, bigint>();
const feedWindowCache = new Map<string, FeedItem[]>();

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

  const feed = useFeed(questionId, market, keys, pairIds);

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
    feedLoading: feed.isPending,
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
  market: Address | undefined,
  keys: Record<PairName, { yes: PoolKey; no: PoolKey }> | undefined,
  pairIds: Record<PairName, Hex> | undefined,
) {
  const client = usePublicClient({ chainId });
  return useQuery({
    queryKey: ["feed", chainId, questionId?.toString()],
    enabled: Boolean(client && market && keys && pairIds && questionId !== undefined),
    refetchInterval: FEED_REFRESH_MS,
    queryFn: async (): Promise<Feed> => {
      if (!client || !keys || !pairIds || questionId === undefined) return { items: [], createdBlock: undefined };
      const head = await client.getBlock();
      const latest = head.number;
      const startBlock = BigInt(deployment.startBlock);
      const cacheKey = `${chainId}:${questionId}`;

      // Trades can only happen before the market closes, and the question is
      // created minutes before that. Estimate the closing block from the
      // chain's block time, so the scan never grows with the question's age.
      let closeBlock = closeBlockCache.get(cacheKey);
      if (closeBlock === undefined) {
        const resolutionTime = await client.readContract({
          address: market!,
          abi: mockBinaryMarketAbi,
          functionName: "resolutionTime",
        });
        const sample = latest > 1_000n ? latest - 1_000n : 0n;
        const past = await client.getBlock({ blockNumber: sample });
        const secondsPerBlock = Number(head.timestamp - past.timestamp) / Number(latest - sample || 1n) || 1;
        const behind = BigInt(Math.max(0, Math.round(Number(head.timestamp - resolutionTime) / secondsPerBlock)));
        closeBlock = latest - behind + CLOSE_MARGIN;
        if (behind > 0n) closeBlockCache.set(cacheKey, closeBlock);
      }
      const scanTo = closeBlock < latest ? closeBlock : latest;

      // Public RPCs cap eth_getLogs at 1,000 blocks and rate-limit callers,
      // so the creation block is found once (walking back in windows) and
      // finished windows are kept; each refresh only reads the open one.
      let createdBlock = createdBlockCache.get(cacheKey);
      const searchFloor = scanTo > MAX_SEARCH ? scanTo - MAX_SEARCH : 0n;
      const lowest = searchFloor > startBlock ? searchFloor : startBlock;
      for (let to = scanTo; createdBlock === undefined && to >= lowest; to -= LOG_RANGE) {
        const from = to - LOG_RANGE + 1n > lowest ? to - LOG_RANGE + 1n : lowest;
        const created = await client.getContractEvents({
          address: deployment.factory,
          abi: sumoDemoFactoryAbi,
          eventName: "QuestionCreated",
          args: { id: questionId },
          fromBlock: from,
          toBlock: to,
        });
        if (created[0]) {
          createdBlock = created[0].blockNumber;
          createdBlockCache.set(cacheKey, createdBlock);
        }
      }
      const fromBlock = createdBlock ?? startBlock;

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

      const items: FeedItem[] = [];
      for (let from = fromBlock; from <= scanTo; from += LOG_RANGE) {
        const end = from + LOG_RANGE - 1n;
        const to = end < scanTo ? end : scanTo;
        const windowKey = `${cacheKey}:${from}`;
        let window = feedWindowCache.get(windowKey);
        if (!window) {
          const [swaps, arbitrages] = await Promise.all([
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
          window = [];
          for (const log of swaps) {
            const pool = pools.get(log.args.id!);
            if (!pool) continue;
            // Swap amounts are the swapper's deltas: negative is what it paid.
            const outcomeDelta = pool.outcomeIsToken0 ? log.args.amount0! : log.args.amount1!;
            const usdcDelta = pool.outcomeIsToken0 ? log.args.amount1! : log.args.amount0!;
            if (usdcDelta >= 0n) continue;
            window.push({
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
            window.push({
              kind: "arbitrage",
              key: `${log.transactionHash}-${log.logIndex}`,
              block: log.blockNumber,
              pair: log.args.pairId === pairIds.sumo ? "sumo" : "plain",
              profit: log.args.profit!,
              hash: log.transactionHash,
            });
          }
          // A full window well behind the head can't change any more.
          if (end + FINALITY_MARGIN < latest) feedWindowCache.set(windowKey, window);
        }
        items.push(...window);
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
  // The news is the biggest trade on the SUMO pair (it stops at 0.95, so its
  // size depends on the pool, not on a fixed amount).
  let newsBlock: bigint | undefined;
  let biggest = 0n;
  for (const item of feed?.items ?? []) {
    if (item.kind === "trade" && item.pair === "sumo" && item.usdcIn > biggest) {
      biggest = item.usdcIn;
      newsBlock = item.block;
    }
  }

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
            const calls = [
              { address: deployment.hook, abi: sumoHookAbi, functionName: "pairState", args: [market] },
              { address: deployment.factory, abi: sumoDemoFactoryAbi, functionName: "plainState", args: [questionId] },
            ] as const;
            // One request per block where Multicall3 exists; Anvil has none.
            const [sumo, plain] = isLocal
              ? await Promise.all([
                  client.readContract({ ...calls[0], blockNumber: block }),
                  client.readContract({ ...calls[1], blockNumber: block }),
                ])
              : await client.multicall({ contracts: calls, blockNumber: block, allowFailure: false });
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
