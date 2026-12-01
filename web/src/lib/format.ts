// Number formats from spec 07 §5: two decimals, grouped thousands, the unit
// always written, and never the 6 or 18 decimals of the chain.
const ONE_USDC = 1_000_000n;
const ONE = 10n ** 18n;

const grouped = new Intl.NumberFormat("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 });

export function formatUsdc(value: bigint): string {
  if (value > 0n && value < ONE_USDC / 100n) return "< 0.01 USDC";
  return `${grouped.format(Number(value) / 1e6)} USDC`;
}

export function formatSignedUsdc(value: bigint): string {
  const sign = value > 0n ? "+" : value < 0n ? "−" : "";
  return `${sign}${formatUsdc(value < 0n ? -value : value)}`;
}

export function formatPrice(value: bigint): string {
  return (Number((value * 10_000n) / ONE) / 10_000).toFixed(2);
}

/** Fees in pips (1,000,000 = 100%). */
export function formatFee(pips: number): string {
  return `${(pips / 10_000).toFixed(2)}%`;
}

export function shortHash(hash: string): string {
  return `${hash.slice(0, 6)}…${hash.slice(-4)}`;
}
