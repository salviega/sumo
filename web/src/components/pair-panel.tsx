import { formatPrice, formatUsdc } from "@/lib/format";

import type { PairView } from "./use-demo";

const ONE = 10n ** 18n;

type Props = {
  title: string;
  subtitle: string;
  pair: PairView | undefined;
  highlight?: boolean;
};

/** One side of the scoreboard. The SUMO and plain panels are identical on
 * purpose: the same numbers, the same order, so the eye compares them. */
export function PairPanel({ title, subtitle, pair, highlight = false }: Props) {
  return (
    <section
      aria-label={title}
      className={`flex flex-col gap-6 border bg-paper p-5 sm:p-6 ${highlight ? "border-ink border-2" : "border-line"}`}
    >
      <header>
        <h2 className="font-display text-2xl font-bold">{title}</h2>
        <p className="text-sm text-soft">{subtitle}</p>
      </header>

      {pair ? <SumBar pYes={pair.pYes} pNo={pair.pNo} /> : <Skeleton className="h-20" />}

      <dl className="grid grid-cols-1 gap-5">
        <Figure label="Taken by arbitrage" value={pair ? formatUsdc(pair.taken) : undefined} />
        <Figure label="LP if YES resolves" value={pair ? formatUsdc(pair.ifYes) : undefined} hint="of 2,000.00 USDC put in" />
      </dl>
    </section>
  );
}

function SumBar({ pYes, pNo }: { pYes: bigint; pNo: bigint }) {
  const sum = pYes + pNo;
  // The bar is 1.00 wide; anything above 1 spills past the end mark.
  const scale = sum > ONE ? sum : ONE;
  const pct = (value: bigint) => `${Number((value * 10_000n) / scale) / 100}%`;
  const off = sum > ONE + ONE / 1000n || sum + ONE / 1000n < ONE;

  return (
    <div className="flex flex-col gap-2">
      <p className="flex items-baseline justify-between gap-4 tabular-nums">
        <span className="font-semibold">
          <span className="text-yes">YES {formatPrice(pYes)}</span>
          <span className="text-soft"> · </span>
          <span className="text-no">NO {formatPrice(pNo)}</span>
        </span>
        <span className={`font-display text-xl font-bold ${off ? "underline decoration-2 underline-offset-4" : ""}`}>
          = {formatPrice(sum)}
        </span>
      </p>
      <div className="relative h-4 w-full border border-ink" role="img" aria-label={`YES plus NO equals ${formatPrice(sum)}`}>
        <div className="absolute inset-y-0 left-0 bg-yes" style={{ width: pct(pYes) }} />
        <div className="absolute inset-y-0 bg-no" style={{ left: pct(pYes), width: pct(pNo) }} />
        {sum > ONE && (
          <div
            className="absolute inset-y-[-6px] w-0.5 bg-ink"
            style={{ left: pct(ONE) }}
            title="1.00"
            aria-hidden
          />
        )}
      </div>
      <p className="text-sm text-soft">
        {off ? "Out of balance: someone can buy or sell both sides for a profit." : "Sums to 1: nothing for an arbitrageur to take."}
      </p>
    </div>
  );
}

function Figure({ label, value, hint }: { label: string; value: string | undefined; hint?: string }) {
  return (
    <div>
      <dt className="text-sm font-semibold text-soft">{label}</dt>
      <dd className="font-display text-3xl font-bold tabular-nums sm:text-4xl">
        {value ?? <Skeleton className="mt-1 h-9 w-48" />}
      </dd>
      {hint && <p className="text-sm text-soft">{hint}</p>}
    </div>
  );
}

export function Skeleton({ className = "" }: { className?: string }) {
  return <span className={`block animate-pulse bg-line/60 ${className}`} aria-hidden />;
}
