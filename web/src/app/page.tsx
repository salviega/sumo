import { ConnectButton } from "@rainbow-me/rainbowkit";

// Placeholder for the Demo screen (04 §5), built in Phase 3 of the plan.
export default function DemoPage() {
  return (
    <main className="mx-auto flex w-full max-w-5xl flex-1 flex-col gap-8 px-4 py-10">
      <header className="flex items-center justify-between">
        <span className="font-display text-2xl font-bold">sumo</span>
        <ConnectButton />
      </header>
      <section className="flex flex-col gap-3">
        <h1 className="font-display text-4xl font-bold">YES + NO = 1. Always.</h1>
        <p className="max-w-2xl text-soft">
          SUMO is a Uniswap v4 hook that keeps the YES and NO pools of a
          prediction market summing to 1, so liquidity providers stop losing on
          both sides when news moves the price.
        </p>
      </section>
    </main>
  );
}
