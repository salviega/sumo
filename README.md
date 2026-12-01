# SUMO

A Uniswap v4 hook that makes the YES and NO pools of a prediction market behave
as one pair that always sums to 1, so liquidity providers stop losing on both
pools at once, keep the value of rebalancing, and earn fees that rise as
resolution approaches.

Built for the **UHI Hookathon** (Uniswap Hook Incubator, cohort UHI 11).

**Partner integration: Unichain.** The hook and the live demo run on Unichain
Sepolia, against Uniswap's canonical v4 PoolManager there.

**Live demo:** https://sumo-five-kappa.vercel.app (Unichain Sepolia)

**Status:** Phase 5, submission (see the [work plan](./spec/definicion/08_plan-de-trabajo.md)).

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

## Deployed on Unichain Sepolia (chain 1301)

Against Uniswap's canonical v4 PoolManager. All contracts are verified on
Sourcify.

| Contract | Address |
| --- | --- |
| SumoHook | [`0xcbeDd3497040edB3b688BF781f07128269502AC0`](https://unichain-sepolia.blockscout.com/address/0xcbeDd3497040edB3b688BF781f07128269502AC0) |
| SumoSwapRouter | [`0x047E227CcF41eD288EaB504C6E45EA68bAF5bbBA`](https://unichain-sepolia.blockscout.com/address/0x047E227CcF41eD288EaB504C6E45EA68bAF5bbBA) |
| SumoDemoFactory | [`0x2aCbA238E06eC8625ee83a91Da991EC2b0282FB8`](https://unichain-sepolia.blockscout.com/address/0x2aCbA238E06eC8625ee83a91Da991EC2b0282FB8) |
| DemoArbitrageur | [`0xd8aD7ce6BCE3A8F7C36E855D0Ae264699003cd1C`](https://unichain-sepolia.blockscout.com/address/0xd8aD7ce6BCE3A8F7C36E855D0Ae264699003cd1C) |
| MockUSDC | [`0xceEc58ab32b095b5e5509F9B6B84b17271777c76`](https://unichain-sepolia.blockscout.com/address/0xceEc58ab32b095b5e5509F9B6B84b17271777c76) |
| PoolManager (Uniswap) | [`0x00B036B58a818B1BC34d502D3fE730Db729e62AC`](https://unichain-sepolia.blockscout.com/address/0x00B036B58a818B1BC34d502D3fE730Db729e62AC) |

## Evidence

- `pnpm test`: 51 tests; `pnpm test:invariant`: 10,000 runs per invariant,
  no violations; `pnpm coverage`: 97.9% on `SumoHook.sol`.
- The pitch scenario on Unichain Sepolia (question 1 of the factory): with the
  same trades, arbitrage took 42.76 USDC from the plain pair and 0 from SUMO;
  if YES resolves, the SUMO LP holds 1,989.00 USDC vs 1,858.19 for the plain LP.
- Demo video: _coming with the submission._

## License

[MIT](./LICENSE)
