"use client";

import { useRouter, useSearchParams } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { useReadContract } from "wagmi";

import { mockBinaryMarketAbi } from "bots/artifacts";
import { chainId, chainName, deployment } from "@/lib/chain";
import { formatFee, formatSignedUsdc, formatUsdc } from "@/lib/format";

import { CreateQuestion } from "./create-question";
import { PairPanel, Skeleton } from "./pair-panel";
import { TradeFeed } from "./trade-feed";
import { ValueChart } from "./value-chart";
import { useDemo, useQuestionCount, useRunStatus } from "./use-demo";

const STATUS = ["Active", "Closed", "Resolved"] as const;

export function Demo() {
  const router = useRouter();
  const params = useSearchParams();
  const count = useQuestionCount();
  const [creating, setCreating] = useState(false);

  const fromUrl = params.get("q");
  const latest = count.data !== undefined && count.data > 0n ? count.data - 1n : undefined;
  const questionId = fromUrl !== null && /^\d+$/.test(fromUrl) ? BigInt(fromUrl) : latest;

  const onCreated = useCallback(
    (id: bigint) => {
      setCreating(false);
      router.replace(`/?q=${id}`, { scroll: false });
    },
    [router],
  );

  if (count.isLoading) return <Skeleton className="h-96" />;
  if (count.error) {
    return (
      <p className="border border-ink p-4">
        Couldn&apos;t read the demo contracts on {chainName}. Check that the node is running, then reload.
      </p>
    );
  }
  if (questionId === undefined || creating) {
    return (
      <div className="flex flex-col gap-4">
        <CreateQuestion onCreated={onCreated} />
        {creating && (
          <button type="button" onClick={() => setCreating(false)} className="min-h-11 self-start underline">
            Back to the current question
          </button>
        )}
      </div>
    );
  }
  return <Scoreboard questionId={questionId} onNewQuestion={() => setCreating(true)} />;
}

function Scoreboard({ questionId, onNewQuestion }: { questionId: bigint; onNewQuestion: () => void }) {
  const demo = useDemo(questionId);
  const run = useRunStatus(questionId);
  const [startError, setStartError] = useState<string>();
  const [starting, setStarting] = useState(false);
  const now = useNow();
  const resolutionTime = useReadContract({
    chainId,
    address: demo.question?.market,
    abi: mockBinaryMarketAbi,
    functionName: "resolutionTime",
    query: { enabled: Boolean(demo.question) },
  });
  const questionText = useReadContract({
    chainId,
    address: demo.question?.market,
    abi: mockBinaryMarketAbi,
    functionName: "question",
    query: { enabled: Boolean(demo.question) },
  });

  if (demo.error) {
    return <p className="border border-ink p-4">Question {questionId.toString()} doesn&apos;t exist on {chainName}.</p>;
  }

  const state = demo.sumoState;
  const status = state ? STATUS[state.status] : undefined;
  const swaps = state?.swapCount ?? 0n;
  const running = run.data === "running";
  const ran = swaps > 0n && !running;
  const secondsLeft = resolutionTime.data && now ? Number(resolutionTime.data) - now : undefined;
  const difference = demo.pairs ? demo.pairs.sumo.ifYes - demo.pairs.plain.ifYes : undefined;

  async function start() {
    setStarting(true);
    setStartError(undefined);
    const response = await fetch("/api/demo/start", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ questionId: questionId.toString() }),
    });
    if (!response.ok) {
      const body = (await response.json().catch(() => ({}))) as { error?: string };
      setStartError(body.error ?? "The bots couldn't start. Try again.");
    }
    await run.refetch();
    setStarting(false);
  }

  return (
    <div className="flex flex-col gap-8">
      <section className="flex flex-col gap-4 border-b border-line pb-6">
        <p className="text-sm font-semibold text-soft">Question {questionId.toString()}</p>
        <h1 className="font-display text-3xl font-bold sm:text-4xl">
          {questionText.data ?? <Skeleton className="h-10 w-3/4" />}
        </h1>
        <p className="tabular-nums text-soft">
          {status === "Active" && secondsLeft !== undefined
            ? `Closes in ${formatDuration(secondsLeft)} · Fee now ${state ? formatFee(state.feeNow) : "…"}`
            : status === "Closed"
              ? "Closed: no more trades. LPs can still withdraw."
              : status === "Resolved"
                ? "Resolved."
                : "…"}
        </p>

        <div className="flex flex-wrap items-center gap-4">
          {ran ? (
            <button type="button" onClick={onNewQuestion} className="min-h-11 bg-ink px-6 text-lg font-bold text-paper">
              New question
            </button>
          ) : (
            <button
              type="button"
              onClick={start}
              disabled={running || starting || status !== "Active"}
              className="min-h-11 bg-accent px-6 text-lg font-bold text-paper disabled:opacity-60"
            >
              {running ? `Bots trading… ${swaps.toString()} of 13 steps` : starting ? "Starting…" : "Start demo"}
            </button>
          )}
          <p className="text-sm text-soft" aria-live="polite">
            {startError ??
              (ran
                ? "This question already ran. Create a new one to run the demo again."
                : running
                  ? "Bots trade on both pairs from their own test wallets. Nothing to sign."
                  : status === "Active"
                    ? "No signature needed: bots trade on both pairs from their own test wallets."
                    : "This question is closed. Create a new one to run the demo.")}
          </p>
        </div>
      </section>

      <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
        <PairPanel title="SUMO" subtitle="YES and NO pools with the SUMO hook" pair={demo.pairs?.sumo} highlight />
        <PairPanel title="Plain pools" subtitle="The same pools without a hook, as today" pair={demo.pairs?.plain} />
      </div>

      <ValueChart points={demo.history} />

      {difference !== undefined && swaps > 0n && (
        <p className="font-display text-2xl font-bold tabular-nums">
          {formatSignedUsdc(difference)} vs plain LP if the news was right
        </p>
      )}

      <details className="border border-line p-4">
        <summary className="min-h-11 cursor-pointer font-semibold">Details</summary>
        {demo.pairs && (
          <dl className="mt-3 grid grid-cols-1 gap-x-8 gap-y-2 text-sm tabular-nums sm:grid-cols-[auto_1fr_1fr]">
            <dt />
            <dd className="font-semibold">SUMO</dd>
            <dd className="font-semibold">Plain</dd>
            <dt className="text-soft">LP at its own prices</dt>
            <dd>{formatUsdc(demo.pairs.sumo.value)}</dd>
            <dd>{formatUsdc(demo.pairs.plain.value)}</dd>
            <dt className="text-soft">LP if NO resolves</dt>
            <dd>{formatUsdc(demo.pairs.sumo.ifNo)}</dd>
            <dd>{formatUsdc(demo.pairs.plain.ifNo)}</dd>
          </dl>
        )}
        <p className="mt-3 text-sm text-soft">
          If the news turns out wrong, the SUMO LP is more exposed to the losing side: SUMO bets that prices move toward
          the truth.
        </p>
        <dl className="mt-3 grid grid-cols-1 gap-1 font-mono text-xs break-all text-soft">
          <dt>Network</dt>
          <dd>{chainName} ({chainId})</dd>
          <dt>Market</dt>
          <dd>{demo.question?.market}</dd>
          <dt>SUMO hook</dt>
          <dd>{deployment.hook}</dd>
        </dl>
      </details>

      <TradeFeed items={demo.feed} loading={demo.feedLoading} error={demo.feedError} />
    </div>
  );
}

/** Unix seconds, ticking once a second so the countdown moves. */
function useNow(): number | undefined {
  const [now, setNow] = useState<number>();
  useEffect(() => {
    const tick = () => setNow(Math.floor(Date.now() / 1000));
    tick();
    const timer = setInterval(tick, 1000);
    return () => clearInterval(timer);
  }, []);
  return now;
}

function formatDuration(seconds: number): string {
  if (seconds <= 0) return "0 s";
  const minutes = Math.floor(seconds / 60);
  return minutes > 0 ? `${minutes} min ${seconds % 60} s` : `${seconds} s`;
}
