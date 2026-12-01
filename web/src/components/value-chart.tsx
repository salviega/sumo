"use client";

import { useEffect, useState } from "react";

import { formatUsdc } from "@/lib/format";

import type { HistoryPoint } from "./use-demo";

// Validated with the dataviz palette checker on Paper (#F5F3EE): both pass
// lightness, chroma, CVD and contrast. Plain is also dashed, never color alone.
const SUMO = "#D02F72";
const PLAIN = "#6D5BD0";
const SEED = 2_000_000_000n;

const L = 52;
const T = 16;
const B = 28;

/** True on phone widths. The SVG always fills its box (width 100%); its
 * viewBox is picked to be close to the real width, so text stays legible. */
function useNarrow() {
  const [narrow, setNarrow] = useState(false);
  useEffect(() => {
    const query = window.matchMedia("(max-width: 479px)");
    const update = () => setNarrow(query.matches);
    update();
    query.addEventListener("change", update);
    return () => query.removeEventListener("change", update);
  }, []);
  return narrow;
}

/** LP value if YES resolves, trade by trade, for both pairs on one axis. */
export function ValueChart({ points }: { points: HistoryPoint[] }) {
  const [hover, setHover] = useState<number>();
  const narrow = useNarrow();
  const W = narrow ? 340 : 720;
  const H = narrow ? 220 : 260;
  // Room on the right for the end labels; on phones they carry only the number.
  const R = narrow ? 52 : 88;
  const ready = points.length >= 2;
  const all = (ready ? points : []).flatMap((p) => [p.sumo, p.plain]).concat(SEED);
  const toNum = (v: bigint) => Number(v) / 1e6;
  const lo = Math.floor(Math.min(...all.map(toNum)) / 50) * 50 - 50;
  const hi = Math.ceil(Math.max(...all.map(toNum)) / 50) * 50 + 25;
  const x = (i: number) => L + ((W - L - R) * i) / Math.max(1, points.length - 1);
  const y = (v: bigint) => T + (H - T - B) * (1 - (toNum(v) - lo) / (hi - lo));
  const line = (key: "sumo" | "plain") => points.map((p, i) => `${x(i).toFixed(1)},${y(p[key]).toFixed(1)}`).join(" ");
  const last = points.length - 1;
  const ticks = Array.from({ length: Math.floor((hi - lo) / 50) + 1 }, (_, i) => lo + i * 50).filter((v) => v % 100 === 0);
  const active = hover !== undefined ? points[hover] : undefined;

  return (
    <section aria-labelledby="chart-title" className="flex min-w-0 flex-col gap-3 border border-line p-5 sm:p-6">
      <header className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 id="chart-title" className="font-display text-xl font-bold">
          LP value if YES resolves, trade by trade
        </h2>
        <ul className="flex gap-4 text-sm" aria-label="Legend">
          <li className="flex items-center gap-2">
            <svg width="24" height="8" aria-hidden><line x1="0" x2="24" y1="4" y2="4" stroke={SUMO} strokeWidth="2" /></svg>SUMO
          </li>
          <li className="flex items-center gap-2">
            <svg width="24" height="8" aria-hidden><line x1="0" x2="24" y1="4" y2="4" stroke={PLAIN} strokeWidth="2" strokeDasharray="5 3" /></svg>Plain pools
          </li>
        </ul>
      </header>

      <div className="relative w-full min-w-0">
        {!ready ? (
          <p className="animate-pulse py-16 text-center text-soft">Reading each block from the chain…</p>
        ) : (
        <>
        <svg
          viewBox={`0 0 ${W} ${H}`}
          className="block h-auto w-full"
          role="img"
          aria-label={`From 2,000 USDC, the SUMO LP ends at ${formatUsdc(points[last].sumo)} and the plain LP at ${formatUsdc(points[last].plain)} if YES resolves.`}
          onPointerMove={(event) => {
            const box = event.currentTarget.getBoundingClientRect();
            const px = ((event.clientX - box.left) / box.width) * W;
            setHover(Math.max(0, Math.min(last, Math.round(((px - L) / (W - L - R)) * last))));
          }}
          onPointerLeave={() => setHover(undefined)}
        >
          {ticks.map((v) => (
            <g key={v}>
              <line x1={L} x2={W - R} y1={y(BigInt(v * 1e6))} y2={y(BigInt(v * 1e6))} stroke="var(--color-line)" />
              <text x={L - 8} y={y(BigInt(v * 1e6)) + 4} textAnchor="end" fontSize="11" fill="var(--color-soft)" className="tabular-nums">
                {v.toLocaleString("en-US")}
              </text>
            </g>
          ))}
          <line x1={L} x2={W - R} y1={y(SEED)} y2={y(SEED)} stroke="var(--color-ink)" strokeDasharray="2 4" />
          <text x={L + 6} y={y(SEED) - 6} fontSize="11" fill="var(--color-soft)">2,000 put in</text>
          {points.map((p, i) =>
            p.label ? (
              <text key={i} x={x(i)} y={H - 8} textAnchor={i === 0 ? "start" : "middle"} fontSize="11" fill="var(--color-soft)">
                {p.label === "News" ? (narrow ? "News" : "News: YES to 0.95") : "Seed"}
              </text>
            ) : null,
          )}
          <polyline points={line("plain")} fill="none" stroke={PLAIN} strokeWidth="2" strokeDasharray="6 4" strokeLinejoin="round" />
          <polyline points={line("sumo")} fill="none" stroke={SUMO} strokeWidth="2" strokeLinejoin="round" />
          <circle cx={x(last)} cy={y(points[last].sumo)} r="4" fill={SUMO} stroke="var(--color-paper)" strokeWidth="2" />
          <circle cx={x(last)} cy={y(points[last].plain)} r="4" fill={PLAIN} stroke="var(--color-paper)" strokeWidth="2" />
          <text x={x(last) + 8} y={y(points[last].sumo) - 4} fontSize="12" fontWeight="600" fill="var(--color-ink)" className="tabular-nums">
            {narrow ? "" : "SUMO "}{toNum(points[last].sumo).toLocaleString("en-US", { maximumFractionDigits: 0 })}
          </text>
          <text x={x(last) + 8} y={y(points[last].plain) + 14} fontSize="12" fontWeight="600" fill="var(--color-ink)" className="tabular-nums">
            {narrow ? "" : "Plain "}{toNum(points[last].plain).toLocaleString("en-US", { maximumFractionDigits: 0 })}
          </text>
          {hover !== undefined && (
            <line x1={x(hover)} x2={x(hover)} y1={T} y2={H - B} stroke="var(--color-ink)" strokeWidth="1" />
          )}
        </svg>
        </>
        )}
        {ready && active && hover !== undefined && (
          <div
            className="pointer-events-none absolute top-2 border border-ink bg-paper px-3 py-2 text-sm tabular-nums"
            style={{ left: `${(x(hover) / W) * 100}%`, transform: hover > last / 2 ? "translateX(-105%)" : "translateX(5%)" }}
          >
            <p className="font-semibold">{active.label === "News" ? "The news" : active.label === "Seed" ? "Seed" : `Block ${active.block}`}</p>
            <p>SUMO {formatUsdc(active.sumo)}</p>
            <p>Plain {formatUsdc(active.plain)}</p>
          </div>
        )}
      </div>

      {ready && (
      <details>
        <summary className="min-h-11 cursor-pointer text-sm font-semibold">Show the numbers</summary>
        <table className="mt-2 w-full text-left text-sm tabular-nums">
          <thead>
            <tr><th>Block</th><th>SUMO LP</th><th>Plain LP</th></tr>
          </thead>
          <tbody>
            {points.map((p) => (
              <tr key={p.block.toString()} className="border-t border-line">
                <td>{p.label ?? p.block.toString()}</td>
                <td>{formatUsdc(p.sumo)}</td>
                <td>{formatUsdc(p.plain)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </details>
      )}
    </section>
  );
}
