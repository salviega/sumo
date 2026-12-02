# Changelog

All notable changes to this project will be documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
the project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Versioning cadence, while pre-1.0:

- **Work on a branch adds its entry under `Unreleased`, with no version
  number.** A branch cannot know what number is free.
- **The number is assigned when the branch merges to `main`**: the
  `Unreleased` entries become a released section in the same commit.
- **Patch** for ordinary work, **minor** when a phase of
  [the work plan](./spec/definicion/08_plan-de-trabajo.md) closes.

Evidence conventions:

- **Anything that happened on a chain carries its transaction hash** (or the
  deployed address, with the chain).
- **Anything a test proves names the test**, and for the comparison, the
  numbers it printed.

## [Unreleased]

### Added

- Monorepo with `contracts/` (Foundry, from the Uniswap v4-template), `bots/`
  (Node + viem) and `web/` (Next.js + wagmi + RainbowKit), wired through a
  pnpm workspace and root scripts (`pnpm test`, `pnpm dev`, `pnpm build`,
  `pnpm lint`, `pnpm demo:bots`).
- `MockUSDC`, `OutcomeToken`, `IBinaryMarket` and `MockBinaryMarket`: test
  collateral and a binary market with split/merge and resolution, all with
  6 decimals (`test/MockBinaryMarket.t.sol`).
- `PriceMath`: converts a pool's `sqrtPriceX96` to the outcome price in USDC
  and back, for either token order (`test/PriceMath.t.sol`, fuzzed from 0.01
  to 0.99).
- Phase 1 gate passed: a spike hook rebalances the sibling pool to `1 − p`
  inside `afterSwap`, with split/merge, in the same transaction. YES pushed to
  0.70 leaves NO at 0.30 within one tick (`test/Spike.t.sol`).
- `SumoHook`: registers a binary market and creates its YES/USDC and NO/USDC
  pools; LPs deposit USDC and get pair shares (`SumoShare`), and withdraw
  their part with every YES + NO pair merged back into USDC. After every swap
  the hook moves the sibling pool to `1 − p` and rebalances with split/merge;
  the LP fee follows `FeeCurve` (0.30% rising to 5.00% before resolution).
  Only the hook can create its pools or touch their liquidity, and swaps stop
  at resolution time or outside [0.01, 0.99] (`test/SumoHook.t.sol`).
- Invariant suite: YES + NO = 1 within one tick and every idle token backed,
  under random swaps, deposits, withdrawals and time; at the end every LP
  withdraws and nobody takes more than the pair held (`test/Invariants.t.sol`).
- `SumoSwapRouter`: exact-input swaps with a price limit, the same call for
  SUMO and plain pools.
- `SumoDemoFactory` and `DemoArbitrageur`: one call creates a question with a
  SUMO pair and a plain pair funded with 2,000 USDC each; the arbitrageur
  closes YES + NO gaps and records its profit per pair.
- Pitch comparison (`test/Comparison.t.sol`): with the same trades and news
  moving YES to 0.95, the arbitrageur takes 42.76 USDC from the plain pair and
  0 from SUMO; valued at the same prices the SUMO LP holds 1,914.44 vs
  1,893.61 USDC, and 1,989.32 vs 1,858.19 if YES resolves.
- `pnpm test:invariant` (10,000 runs) and `pnpm coverage` (fails under 90%
  line coverage on `SumoHook.sol` and `FeeCurve.sol`).
- Unichain Sepolia deployment (chain 1301) against Uniswap's v4 PoolManager:
  hook `0xcbeDd3497040edB3b688BF781f07128269502AC0`, demo factory
  `0x2aCbA238E06eC8625ee83a91Da991EC2b0282FB8`, all verified on Sourcify. The
  pitch script ran there end to end with the same numbers as on Anvil.
- Local demo: `DeployLocal.s.sol` deploys a v4 PoolManager and SUMO on Anvil
  (`pnpm deploy:local`), `pnpm abi:sync` turns the addresses and ABIs into
  typed modules, and `pnpm demo:local` brings up Anvil, the deploy and the web.
- Demo bots (`pnpm demo:bots`): an informed bot, a noise bot and a keeper run
  the pitch script on both pairs. On Anvil a run takes 44 s and gives the same
  numbers as `Comparison.t.sol`.
- Demo screen: create the question (the only signature), press Start, and
  watch SUMO and the plain pools side by side: YES + NO, what arbitrage took
  and the LP value if YES resolves, plus every trade. `POST /api/demo/start`
  runs the bots once per question and one question at a time.
- Demo chart: LP value if YES resolves, trade by trade, SUMO and plain pools
  on one axis, read on-chain at every block with a trade (one multicall per
  block). Colors validated for color-blind separation; the plain line is also
  dashed and both are labeled; a table view sits under it.
- Web base with the SUMO brand tokens and fonts, and wallet connection for
  Anvil and Unichain Sepolia.
- CI on pull requests: contract format, build and tests; web lint, typecheck
  and build.
- `.githooks/commit-msg`: enforces the Conventional Commits rules from
  `AGENTS.md`; enable it per clone with `git config core.hooksPath .githooks`.

### Fixed

- CI passes again: the web `typecheck` script runs `next typegen` before
  `tsc`, so Next's global route types (`LayoutProps`) exist when CI
  type-checks before building. It had failed with `TS2304: Cannot find name
  'LayoutProps'` on every recent pull request.
- The demo page stays within RPC limits: reads go to a dedicated RPC
  (`NEXT_PUBLIC_RPC_URL`, batched), and the trade feed locates the run with a
  binary search on the hook's `swapCount` instead of scanning logs by age,
  then reads logs only in that range. The public Unichain endpoint had been
  rate-limiting the page (429).
- The trade feed shows a loading state, and an error message when the network
  can't be read, instead of "No trades yet".
- Demo bots no longer fail on load-balanced public RPCs: reads are pinned to
  the last confirmed block and retried, nonces are counted locally and gas
  limits are fixed (an arbitrage had run out of gas on a lagging estimate).
