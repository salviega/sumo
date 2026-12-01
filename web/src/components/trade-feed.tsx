import { explorerTxUrl } from "@/lib/chain";
import { formatUsdc, shortHash } from "@/lib/format";

import type { FeedItem } from "./use-demo";

const PAIR_LABEL = { sumo: "SUMO", plain: "Plain" } as const;

export function TradeFeed({ items, loading, error }: { items: FeedItem[]; loading: boolean; error: boolean }) {
  return (
    <section aria-labelledby="feed-title" className="flex flex-col gap-3">
      <h2 id="feed-title" className="font-display text-xl font-bold">
        Trades
      </h2>
      {error ? (
        <p className="border border-ink p-3">
          Couldn&apos;t read the trades from the network right now. The scoreboard above is still live; the list retries on
          its own.
        </p>
      ) : loading ? (
        <p className="animate-pulse text-soft">Reading trades from the chain…</p>
      ) : items.length === 0 ? (
        <p className="text-soft">
          No trades yet. When you press Start, each bot trade appears here twice: once on SUMO, once on the plain pools.
        </p>
      ) : (
        <ol className="flex flex-col divide-y divide-line border-y border-line" aria-live="polite">
          {items.slice(0, 40).map((item) => (
            <li key={item.key} className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 py-2 tabular-nums">
              {item.kind === "trade" ? (
                <span>
                  Bot bought{" "}
                  <span className={`font-semibold ${item.side === "YES" ? "text-yes" : "text-no"}`}>
                    {formatUsdc(item.received).replace("USDC", item.side)}
                  </span>{" "}
                  for {formatUsdc(item.usdcIn)} · {PAIR_LABEL[item.pair]}
                </span>
              ) : (
                <span className="font-semibold">
                  Arbitrage took {formatUsdc(item.profit)} from {PAIR_LABEL[item.pair].toLowerCase()} LPs
                </span>
              )}
              {explorerTxUrl ? (
                <a
                  href={explorerTxUrl(item.hash)}
                  target="_blank"
                  rel="noreferrer"
                  className="font-mono text-xs text-soft underline underline-offset-2"
                  aria-label={`View transaction ${item.hash} on the explorer`}
                >
                  {shortHash(item.hash)}
                </a>
              ) : (
                <span className="font-mono text-xs text-soft">{shortHash(item.hash)}</span>
              )}
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}
