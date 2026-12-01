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
- Web base with the SUMO brand tokens and fonts, and wallet connection for
  Anvil and Unichain Sepolia.
- CI on pull requests: contract format, build and tests; web lint, typecheck
  and build.
- `.githooks/commit-msg`: enforces the Conventional Commits rules from
  `AGENTS.md`; enable it per clone with `git config core.hooksPath .githooks`.
