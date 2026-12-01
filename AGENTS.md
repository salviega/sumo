# SUMO

A Uniswap v4 hook that makes the YES and NO pools of a prediction market
behave as one pair that always sums to 1, so LPs stop losing on both pools at
once, keep the rebalancing value, and earn fees that rise near resolution.

The definition lives in `spec/definicion/` (numbered documents).
`08_plan-de-trabajo.md` is the phased plan and doubles as the progress log —
completed items are struck through there. `09_roadmap.md` is what comes after
the hackathon. Read `03_bounties.md` before touching anything a judge will see.

## Language

English for everything technical: code, comments, identifiers, commit
messages, PR descriptions, this file, the README, the CHANGELOG and the
interface.

Spanish for the definition documents under `spec/**`. Nothing else.

## Commits

Conventional Commits, mandatory: `<type>(<scope>): <description>`

- Types: feat, fix, docs, refactor, perf, test, build, ci, chore
- Scopes in use: `contracts`, `hook`, `bots`, `web`, `spec`, `repo`, `ci`.
- Description in imperative mood, lowercase, no trailing period, max 72
  characters
- Breaking change: `!` after the scope and a `BREAKING CHANGE: <what breaks>`
  footer

The body is optional. For `feat`, `fix` and breaking changes, the
`CHANGELOG.md` entry already carries the "what changed and why it matters".
For `docs`, `test`, `chore`, `ci` and `build`, add a body whenever the header
alone doesn't explain the reasoning.

Validated by `.githooks/commit-msg`. Every fresh clone must run
`git config core.hooksPath .githooks` once. If the hook rejects the message,
fix it. Never use `--no-verify`.

`feat`, `fix` and breaking changes also go into `CHANGELOG.md` under
`[Unreleased]`. `docs`, `test`, `chore`, `ci` and `build` don't.

## The commit ritual

No commit lands without this, in this order. A failing step is a blocker.

1. **Tests first, and they have failed once.** `pnpm test` passes. A test that
   guards a promise in `04_diseno-de-solucion.md` — YES + NO = 1 after every
   swap, LP solvency, no liquidity outside the hook — was written before the
   code and seen failing for the expected reason. Once `Invariants.t.sol`
   exists, `pnpm test:invariant` passes too, and `pnpm coverage` stays at 90%
   or above on `SumoHook.sol` and `FeeCurve.sol`.
2. `pnpm typecheck` and `pnpm build` — clean.
3. `pnpm fmt:check` and `pnpm lint` — clean.
4. **No hook change without its invariant.** Any change to `SumoHook` or the
   rebalance path keeps `Invariants.t.sol` green with 10,000+ runs before it
   merges.
5. Review whether the change makes any of these stale, and update what it
   does: `spec/definicion/**` (strike through what the commit completes in
   `08`; if a risk closed, say which way), the README, `AGENTS.md`, and
   `.claude/`.
6. `CHANGELOG.md` — add the entry under `Unreleased`, with its evidence. **No
   version number on a branch**: the number is assigned when the branch merges
   to `main` — patch for ordinary work, minor when a phase of the plan closes.
7. **Then check `spec/feedback/`.** If this commit surprised you about Uniswap
   v4 (an opaque error, an undocumented limit, something that worked better
   than expected), write it there the same day with the exact evidence. Most
   commits have nothing here.
8. Then, and only then, commit.
9. **If the branch has an open pull request, the body is part of the
   change.** Update it in the same breath as the push.

**Commit every day.** The judges require code written during the Hookathon;
the commit history is the proof. Small commits, pushed.

**Do not watch the run after pushing.** CI is the second opinion, not the
first. When a failure comes back, reproduce it locally before touching the
fix.

## Branches and deployment

Work happens on `feature/**` (or `fix/**`, `chore/**`), never directly on
`main`. `main` is merged into only through a pull request.

**CI runs on the pull request and nowhere else.**

| Trigger              | Effect                                                              |
| -------------------- | ------------------------------------------------------------------- |
| Push to `feature/**` | Nothing                                                             |
| Pull request         | CI: `forge fmt --check`, `forge build`, `forge test`, lint, typecheck, web build |
| Merge to `main`      | Nothing deploys automatically                                       |

**Contracts are deployed by hand**, first to a local Anvil node and only then
to Unichain Sepolia (`08`, Phase 3 is the gate for Phase 4). A testnet deploy
leaves its evidence in `contracts/broadcast/` (committed for chain 1301,
ignored for 31337) and in `contracts/deployments/<chainId>.json`, which `pnpm abi:sync` turns into `bots/src/generated/` for the bots and the web.
The web deploys to Vercel by hand from `web/`.

## Tests come first

Unit tests are written before the implementation. Write the failing test,
watch it fail for the reason you expect, then make it pass.

- **YES + NO = 1 (`Invariants.t.sol`):** after any sequence of swaps, deposits
  and withdrawals, `|pYes + pNo − 1|` stays within one tick. If it fails, the
  core promise of SUMO is broken.
- **Solvency (`Invariants.t.sol`):** what the hook can return always covers
  the shares it has issued. If it fails, an LP can take someone else's money.
- **No liquidity outside the hook (`SumoHook.t.sol`):** a direct
  `modifyLiquidity` on a SUMO pool reverts.
- **The comparison (`Comparison.t.sol`):** with the pitch scenario (2,000 USDC,
  YES from 0.50 to 0.95), the SUMO LP ends with more than the plain LP.

**The hook doesn't rest on a coverage number alone.** It rests on the tests
above covering every forbidden branch; the 90% floor is a minimum, not the
goal.

## Security

- **No admin keys over funds or fees.** Nobody can pause a market, move the
  inventory or change fee parameters after `createMarket`.
- **Only the hook moves liquidity in SUMO pools.** `beforeAddLiquidity` and
  `beforeRemoveLiquidity` revert for any other sender.
- **Hook callbacks only from the `PoolManager`** (`onlyPoolManager` from
  `BaseHook`).
- **Settle every delta** before the `unlock` closes; never leave the hook
  holding a debt with the `PoolManager`.
- **Bot keys are testnet-only.** `BOT_MNEMONIC` lives only on the server
  (never `NEXT_PUBLIC_`), and `/api/demo/start` runs once per question and one
  at a time.
- **The deployer uses a keystore** (`cast wallet import`, `--account`), not a
  private key in `.env`.

## Stack conventions

| Need                            | Choice                                                     |
| ------------------------------- | ---------------------------------------------------------- |
| Hook base contract              | `BaseHook` from OpenZeppelin `uniswap-hooks` (v4-template) |
| Local v4 deployment in tests    | `test/utils/Deployers.sol` (hookmate artifacts)            |
| ERC-20s in contracts            | OpenZeppelin `ERC20`, `SafeERC20`                          |
| Token units                     | 6 decimals for MockUSDC and outcome tokens                 |
| Wallet and contract calls (web) | wagmi 2 + viem; RainbowKit for the connect button          |
| Contract calls (bots)           | viem, transactions sent one at a time, waiting for receipts |
| Addresses and ABIs              | `abi:sync` output, never hand-copied                       |

`web/package.json` lists the `@x402/*` packages only because
`@coinbase/cdp-sdk` (pulled in by wagmi's Base Account connector) imports them
and Turbopack fails to resolve them otherwise.

## Contract work

Four things are never traded for speed:

1. **The rebalance keeps YES + NO = 1 or reverts the whole swap.** No path
   leaves the pair misaligned.
2. **Every callback is re-entrancy aware.** The hook's own operations on the
   sibling pool (`sender == address(this)`) never trigger another rebalance.
3. **Shares move only in exact proportion to the inventory.** Rounding always
   favors the pool, never the withdrawer.
4. **Fees depend only on `block.timestamp`** and parameters fixed at
   `createMarket`.
