import { ConnectButton } from "@rainbow-me/rainbowkit";
import { Suspense } from "react";

import { Demo } from "@/components/demo";
import { Skeleton } from "@/components/pair-panel";

export default function DemoPage() {
  return (
    <main className="mx-auto flex w-full max-w-5xl flex-1 flex-col gap-8 px-4 py-6 sm:py-10">
      <header className="flex items-center justify-between gap-4">
        <span className="font-display text-2xl font-bold">sumo</span>
        <ConnectButton showBalance={false} chainStatus="icon" />
      </header>

      <section className="flex flex-col gap-3">
        <p className="font-display text-xl font-bold">YES + NO = 1. Always.</p>
        <p className="max-w-3xl text-soft">
          SUMO is a Uniswap v4 hook for prediction markets. It keeps the YES and NO pools summing to 1 after every
          swap, so there&apos;s no gap for arbitrage bots to take from liquidity providers. Below, the same trades hit
          a SUMO pair and a plain pair at the same time.
        </p>
      </section>

      <Suspense fallback={<Skeleton className="h-96" />}>
        <Demo />
      </Suspense>
    </main>
  );
}
