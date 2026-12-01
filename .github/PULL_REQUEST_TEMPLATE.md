# What this changes

<!-- What the reader gets that they did not have before, and why. Not a list
of files — that is what the diff is for. -->

## How it was verified

<!-- What you ran and what it proved. "Tests pass" says less than a specific
claim you can point to. -->

## Hook and pools

<!-- Delete this section if the PR doesn't touch contracts. -->

- [ ] YES + NO = 1 and solvency invariants still hold (`pnpm test:invariant`)
- [ ] No new path lets anyone but the hook add or remove liquidity in SUMO pools
- [ ] Every `PoolManager` delta is settled before the `unlock` closes
- [ ] Deployed addresses and ABIs come from `abi:sync`, not by hand

## Checklist

- [ ] Tests were written before the implementation, and failed first
- [ ] `pnpm test` passes (coverage ≥ 90% on `SumoHook.sol` and `FeeCurve.sol` once they exist)
- [ ] `pnpm typecheck` and `pnpm build` are clean
- [ ] `pnpm fmt:check` and `pnpm lint` are clean
- [ ] No secret or sensitive data in code, URLs or logs
- [ ] `spec/`, `README.md` and `AGENTS.md` are still true after this change
- [ ] `CHANGELOG.md` has the entry

## Anything the reviewer should push back on

<!-- Shortcuts taken, decisions you are unsure about, things left for later.
Silence here reads as "nothing to question", which is rarely true. -->
