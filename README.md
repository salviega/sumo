# SUMO

**YES + NO = 1. Always.**

SUMO is a Uniswap v4 hook that makes the YES and NO pools of a prediction
market behave as one pair that always sums to 1. Liquidity providers stop
losing on both pools at once, keep the value that arbitrage bots take today,
and earn fees that rise as resolution approaches. Traders swap as usual.

Built for the **UHI Hookathon** (Uniswap Hook Incubator, cohort UHI 11).

| | |
| --- | --- |
| **Demo video** | [youtube.com/watch?v=pbfgz8NjhDM](https://www.youtube.com/watch?v=pbfgz8NjhDM) (4:54, pitch + live demo) |
| **Live demo** | https://sumo-hook.vercel.app (Unichain Sepolia) |
| **Hook** | [`0xcbeDd3497040edB3b688BF781f07128269502AC0`](https://unichain-sepolia.blockscout.com/address/0xcbeDd3497040edB3b688BF781f07128269502AC0) on Unichain Sepolia |
| **Partner integration** | **Unichain** ([details](#partner-integrations)) |
| **Hook code** | [`contracts/src/SumoHook.sol`](./contracts/src/SumoHook.sol) |

## Results

Same market, same 2,000 USDC per LP at 0.50, same 13 trades on both pairs,
with news pushing YES to 0.95. Measured on Unichain Sepolia (question 1 of the
demo factory); the same scenario runs as a test in
[`Comparison.t.sol`](./contracts/test/Comparison.t.sol).

| | SUMO pair | Plain v4 pair |
| --- | ---: | ---: |
| YES + NO after every swap | 1.00 | drifts (1.01, 1.06, …) |
| Taken from LPs by arbitrage | **0.00 USDC** | 42.76 USDC |
| LP holdings if YES resolves | **1,989.00 USDC** | 1,858.19 USDC |

## The problem

A binary prediction market issues two tokens. One YES plus one NO can always
be minted from 1 USDC (split) or redeemed for 1 USDC (merge), so
`price(YES) + price(NO) = 1`. On an AMM, though, YES/USDC and NO/USDC are two
independent pools that do not know about each other.

1. **LPs lose twice.** When news arrives, the winning pool is drained and the
   losing pool is filled. An LP in both pools loses in both.
2. **Third parties keep the rebalancing value.** Every time the pools drift
   (YES + NO ≠ 1), an external arbitrage bot closes the gap with split/merge
   and keeps the profit, paid by the LPs.
3. **Fees ignore risk.** The fee is the same a month before resolution and a
   minute before, when traders know the most and LPs are most exposed.

So LPs stay away, pools stay thin, and small markets get no liquidity.

## The idea

Treat YES and NO as what they are: **one pair whose prices sum to 1**. SUMO
owns the liquidity of both pools and keeps them consistent inside every swap,
so there is never a gap for anyone else to take.

- **Pair rebalancing.** After a swap in one pool, the hook moves the sibling
  pool to `1 − p` in the same transaction.
- **Inventory through split/merge.** The hook mints or redeems YES + NO pairs
  against the collateral to rebalance its own inventory, which is what
  arbitrage bots would otherwise do for profit.
- **Time-based fee.** The LP fee rises from 0.30% toward 5.00% as resolution
  approaches.
- **One deposit.** The LP deposits USDC once and gets pair shares; no ranges,
  no manual rebalancing.

## How the hook works

`SumoHook` extends OpenZeppelin's `BaseHook` and uses five callbacks:

| Callback | What it does |
| --- | --- |
| `beforeInitialize` | Only the hook can create its pools (via `createMarket`). |
| `beforeAddLiquidity` / `beforeRemoveLiquidity` | Revert for anyone but the hook: it owns all liquidity in both pools. |
| `beforeSwap` | Returns the fee from `FeeCurve` with the override flag; blocks swaps after resolution or outside [0.01, 0.99]. |
| `afterSwap` | Rebalances the sibling pool (below). |

**The rebalance, inside `afterSwap`** ([`_rebalance`](./contracts/src/SumoHook.sol)):

1. Take all of the hook's liquidity out of the sibling pool.
2. With the pool empty, a 1-wei swap moves its price exactly to `1 − p`
   without exchanging tokens.
3. Split or merge so the outcome tokens and USDC have equal value at the new
   price.
4. Put the liquidity back, settle every delta, and check that YES + NO is
   within one tick of 1. If not, the whole swap reverts.

The hook's own calls on the sibling pool do not trigger another rebalance:
v4's `noSelfCall` skips a hook's callbacks when the hook itself is the caller.

**The fee curve** ([`FeeCurve.sol`](./contracts/src/libraries/FeeCurve.sol))
is flat at `baseFee` until `rampStart` before resolution, then rises
quadratically to `maxFee`. It depends only on `block.timestamp` and
parameters fixed at `createMarket`; no one can change them afterwards. The
demo uses 0.30% → 5.00% over the last 10 minutes.

**Safety rules the code keeps:** no admin keys over funds or fees; only the
hook moves liquidity in SUMO pools; callbacks only from the `PoolManager`;
every delta settled before `unlock` closes; withdrawal rounding favors the
pool.

## Live demo

https://sumo-hook.vercel.app runs on Unichain Sepolia.

1. Connect a wallet and create a question. That one signature deploys a test
   market, a SUMO pair and a plain v4 pair, each funded with 2,000 test USDC.
2. Press **Start demo**. Three bots trade from their own wallets: a noise
   trader, an informed trader who pushes YES to 0.95 on the news, and an
   arbitrage bot. Every trade hits both pairs.
3. Watch the two panels side by side: SUMO stays at 1.00 while the plain pair
   drifts and leaks value to the arbitrage bot.

## Partner integrations

- **Unichain.** The hook, the demo contracts and the live demo run on
  Unichain Sepolia (chain 1301), against Uniswap's canonical v4 `PoolManager`
  there. All contracts are verified on Sourcify.

| Contract | Address |
| --- | --- |
| SumoHook | [`0xcbeDd3497040edB3b688BF781f07128269502AC0`](https://unichain-sepolia.blockscout.com/address/0xcbeDd3497040edB3b688BF781f07128269502AC0) |
| SumoSwapRouter | [`0x047E227CcF41eD288EaB504C6E45EA68bAF5bbBA`](https://unichain-sepolia.blockscout.com/address/0x047E227CcF41eD288EaB504C6E45EA68bAF5bbBA) |
| SumoDemoFactory | [`0x2aCbA238E06eC8625ee83a91Da991EC2b0282FB8`](https://unichain-sepolia.blockscout.com/address/0x2aCbA238E06eC8625ee83a91Da991EC2b0282FB8) |
| DemoArbitrageur | [`0xd8aD7ce6BCE3A8F7C36E855D0Ae264699003cd1C`](https://unichain-sepolia.blockscout.com/address/0xd8aD7ce6BCE3A8F7C36E855D0Ae264699003cd1C) |
| MockUSDC | [`0xceEc58ab32b095b5e5509F9B6B84b17271777c76`](https://unichain-sepolia.blockscout.com/address/0xceEc58ab32b095b5e5509F9B6B84b17271777c76) |
| PoolManager (Uniswap) | [`0x00B036B58a818B1BC34d502D3fE730Db729e62AC`](https://unichain-sepolia.blockscout.com/address/0x00B036B58a818B1BC34d502D3fE730Db729e62AC) |

## Tests

Foundry, written before the implementation.

| Suite | What it proves |
| --- | --- |
| [`Invariants.t.sol`](./contracts/test/Invariants.t.sol) | YES + NO = 1 within one tick and every LP share backed, under random swaps, deposits, withdrawals and time (10,000 runs, no violations). |
| [`SumoHook.t.sol`](./contracts/test/SumoHook.t.sol) | Deposits, withdrawals, rebalancing, fees, and every forbidden path (direct liquidity, swaps after resolution, out-of-range prices). |
| [`Comparison.t.sol`](./contracts/test/Comparison.t.sol) | The pitch scenario: arbitrage 0 vs 42.76 USDC; LP 1,989 vs 1,858 USDC if YES resolves. |
| [`FeeCurve.t.sol`](./contracts/test/FeeCurve.t.sol), [`PriceMath.t.sol`](./contracts/test/PriceMath.t.sol) | Fee ramp and price conversion (fuzzed from 0.01 to 0.99). |
| [`DemoFactory.t.sol`](./contracts/test/DemoFactory.t.sol), [`MockBinaryMarket.t.sol`](./contracts/test/MockBinaryMarket.t.sol) | One-call demo setup; split, merge and resolution. |

`pnpm test`: 51 tests. `pnpm coverage`: 97.9% on `SumoHook.sol`. CI runs
format, build, tests, lint, typecheck and the web build on every pull request.

## Run it locally

Requirements: [Foundry](https://getfoundry.sh), Node 22 and pnpm.

```sh
git clone --recurse-submodules https://github.com/salviega/sumo.git
cd sumo
pnpm install

pnpm test            # contract tests
pnpm test:invariant  # 10,000-run invariant suite
pnpm coverage        # fails under 90% on SumoHook and FeeCurve
pnpm demo:local      # Anvil + deploy + web on http://localhost:3000
```

With `pnpm demo:local` running, import Anvil account 1 into your wallet
(mnemonic `test test test test test test test test test test test junk`,
index 1), create a question on the page and press **Start demo**. The same
run works from a terminal with `pnpm demo:bots`.

## Repository layout

| Path | What |
| --- | --- |
| `contracts/` | Foundry project: `SumoHook`, `FeeCurve`, router, demo factory, mocks and tests |
| `bots/` | Node + viem bots that drive the demo |
| `web/` | Next.js + wagmi demo screen |
| `spec/definicion/` | Product and technical specification (Spanish) |
| `spec/feedback/` | Log of what we found building on Uniswap v4 |

## Limitations and next steps

This is a hackathon version: testnet only, not audited, not gas-optimized.

- **Mock market.** The demo uses `MockBinaryMarket`. Next: adapters for real
  markets with split/merge (Seer, Omen, Polymarket's CTF) behind
  `IBinaryMarket`.
- **Binary only.** Next: N-outcome markets whose prices sum to 1.
- **Full-range liquidity.** Capital-efficient only near 0.50. Next:
  concentrated ranges managed by the hook.
- **Time-only fee.** Next: fees that also react to volatility and trade size.
- **Directional bet.** SUMO moves liquidity toward the price the market
  reports. If the news turns out wrong, the SUMO LP is more exposed than a
  plain LP; in exchange, it never leaks value to arbitrage.

Full roadmap: [`spec/definicion/09_roadmap.md`](./spec/definicion/09_roadmap.md).

## License

[MIT](./LICENSE)
