// Single source for name, title, description and keywords (07 §8). Metadata,
// manifest, robots and sitemap read from here; no SEO text lives elsewhere.
export const site = {
  name: "SUMO",
  title: "SUMO — Rebalancing pools for prediction markets",
  description:
    "A Uniswap v4 hook that keeps YES and NO pools summing to 1, so LPs stop losing on both sides and earn fees that rise near resolution.",
  keywords: [
    "Uniswap v4",
    "hook",
    "prediction markets",
    "outcome tokens",
    "liquidity",
    "rebalancing",
    "dynamic fees",
    "Unichain",
  ],
  repo: "https://github.com/salviega/sumo",
  url: process.env.NEXT_PUBLIC_SITE_URL ?? "http://localhost:3000",
} as const;
