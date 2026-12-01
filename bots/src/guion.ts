// The demo script (spec 04 §4.2): noise, the news, noise. The same amounts
// as contracts/test/Comparison.t.sol, so the demo reproduces the test.

export type Step = {
  phase: "noise" | "news";
  side: "yes" | "no";
  /** USDC spent, 6 decimals. */
  usdcIn: bigint;
  /** The trade stops if the outcome reaches this price (18 decimals). */
  limitPrice: bigint;
};

const usdc = (amount: number) => BigInt(amount) * 1_000_000n;
const price = (value: number) => BigInt(Math.round(value * 1e6)) * 10n ** 12n;

const noise = (amounts: number[], limit: number): Step[] =>
  amounts.map((amount, i) => ({
    phase: "noise",
    side: i % 2 === 0 ? "yes" : "no",
    usdcIn: usdc(amount),
    limitPrice: price(limit),
  }));

export const demoScript: Step[] = [
  ...noise([40, 25, 60, 30, 50, 20], 0.9),
  { phase: "news", side: "yes", usdcIn: usdc(100_000), limitPrice: price(0.95) },
  ...noise([30, 15, 45, 10, 35, 20], 0.97),
];
