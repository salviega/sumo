# SUMO

A Uniswap v4 hook that makes the YES and NO pools of a prediction market behave
as one pair that always sums to 1, so liquidity providers stop losing on both
pools at once, keep the value of rebalancing, and earn fees that rise as
resolution approaches.

Built for the **UHI Hookathon** (Uniswap Hook Incubator, cohort UHI 11).

**No partner integrations.**

**Status:** Phase 4, deploy to Unichain Sepolia and Vercel (see the [work plan](./spec/definicion/08_plan-de-trabajo.md)).

## How it works

- **Pair rebalancing:** after every swap in one pool, the hook moves the
  sibling pool to `1 − p` inside the same transaction.
- **Inventory via split/merge:** the hook creates or redeems YES + NO pairs
  against the collateral, so no external arbitrageur captures the gap.
- **Time-based fees:** the fee rises from a base to a maximum as the market's
  resolution time approaches, when informed flow is most dangerous for LPs.

The demo runs a SUMO pair and a plain pair (v4 pools without the hook) side by
side: the presenter signs one transaction to create a question, then bots run
the same trades on both pairs.

## Repository layout

| Path         | What                                                   |
| ------------ | ------------------------------------------------------ |
| `contracts/` | Foundry project: the hook, mocks and tests             |
| `bots/`      | Node bots that drive the demo                           |
| `web/`       | Next.js demo screen                                    |
| `spec/`      | Product and technical specification (Spanish)          |

## How to run

Requirements: [Foundry](https://getfoundry.sh), Node 22 and pnpm.

```sh
git clone --recurse-submodules https://github.com/salviega/sumo.git
cd sumo
pnpm install

pnpm test            # contract tests (Foundry)
pnpm test:invariant  # 10,000-run invariant suite
pnpm demo:local      # Anvil + deploy + web on http://localhost:3000
```

With `pnpm demo:local` running, import Anvil account 1 into your wallet
(mnemonic `test test test test test test test test test test test junk`,
index 1), create a question on the page and press **Start demo**. The same
script runs from a terminal with `pnpm demo:bots`.

## Documentation

- [`spec/README.md`](./spec/README.md): start here
- [`spec/definicion/`](./spec/definicion/): full specification
- [`spec/feedback/`](./spec/feedback/): log of what we found building on Uniswap v4
- [`AGENTS.md`](./AGENTS.md): repository rules

## Evidence

_Filled in as phases close: test output, deployed addresses, transaction
hashes and the demo video._

## License

[MIT](./LICENSE)
