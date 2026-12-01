// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {CurrencySettler} from "@openzeppelin/uniswap-hooks/src/utils/CurrencySettler.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {IPoolManager, SwapParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {FixedPoint96} from "@uniswap/v4-core/src/libraries/FixedPoint96.sol";

import {IBinaryMarket} from "../interfaces/IBinaryMarket.sol";
import {PriceMath} from "../libraries/PriceMath.sol";

/// @notice The demo's arbitrage bot, on-chain. When YES + NO drifts away
/// from 1 it buys both sides and merges them (sum below 1), or splits and
/// sells both (sum above 1), and keeps the difference. This is the value
/// that today leaves LPs (spec 01, problem 2). On a SUMO pair there is never
/// a gap to take.
contract DemoArbitrageur is IUnlockCallback {
    using StateLibrary for IPoolManager;
    using CurrencySettler for Currency;
    using SafeERC20 for IERC20;

    error OnlyPoolManager();
    error NotProfitable();

    event Arbitraged(bytes32 indexed pairId, IBinaryMarket indexed market, bool bought, uint256 amount, uint256 profit);

    uint256 internal constant ONE = 1e18;
    /// @dev Gaps smaller than this aren't worth two swaps of fees (2 x 0.30%).
    uint256 public constant MARGIN = 0.006e18;

    IPoolManager public immutable poolManager;
    mapping(bytes32 pairId => uint256) public profit;

    struct Arb {
        PoolKey yesKey;
        PoolKey noKey;
        IBinaryMarket market;
        bool buy;
        uint256 amount;
    }

    constructor(IPoolManager poolManager_) {
        poolManager = poolManager_;
    }

    function pairId(PoolKey memory yesKey, PoolKey memory noKey) public pure returns (bytes32) {
        return keccak256(abi.encode(yesKey.toId(), noKey.toId()));
    }

    /// @return gained USDC kept by the arbitrageur; 0 when there is no gap.
    function arb(PoolKey calldata yesKey, PoolKey calldata noKey, IBinaryMarket market)
        external
        returns (uint256 gained)
    {
        Currency usdc = Currency.wrap(address(market.collateral()));
        Side memory yes = _side(yesKey, usdc);
        Side memory no = _side(noKey, usdc);
        uint256 sum = _price(yes, 0, false) + _price(no, 0, false);

        bool buy;
        uint256 amount;
        if (sum + MARGIN < ONE) {
            (buy, amount) = (true, _solve(yes, no, true, ONE - MARGIN));
        } else if (sum > ONE + MARGIN) {
            (buy, amount) = (false, _solve(yes, no, false, ONE + MARGIN));
        }
        if (amount == 0) return 0;

        gained = abi.decode(poolManager.unlock(abi.encode(Arb(yesKey, noKey, market, buy, amount))), (uint256));
        bytes32 id = pairId(yesKey, noKey);
        profit[id] += gained;
        emit Arbitraged(id, market, buy, amount, gained);
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();
        Arb memory a = abi.decode(data, (Arb));
        Currency usdc = Currency.wrap(address(a.market.collateral()));
        Currency yesToken = Currency.wrap(address(a.market.yesToken()));
        Currency noToken = Currency.wrap(address(a.market.noToken()));

        // Buy: exact output of `amount` of each side. Sell: exact input.
        uint256 usdcIn = _swapOutcome(a.yesKey, usdc, a.buy, a.amount);
        usdcIn += _swapOutcome(a.noKey, usdc, a.buy, a.amount);

        uint256 gained;
        if (a.buy) {
            // usdcIn is what both buys cost; merging the pairs pays it back.
            yesToken.take(poolManager, address(this), a.amount, false);
            noToken.take(poolManager, address(this), a.amount, false);
            a.market.merge(a.amount);
            if (a.amount <= usdcIn) revert NotProfitable();
            gained = a.amount - usdcIn;
            usdc.settle(poolManager, address(this), usdcIn, false);
        } else {
            // usdcIn is what both sells paid; splitting covers the tokens sold.
            if (usdcIn <= a.amount) revert NotProfitable();
            gained = usdcIn - a.amount;
            usdc.take(poolManager, address(this), usdcIn, false);
            a.market.collateral().forceApprove(address(a.market), a.amount);
            a.market.split(a.amount);
            yesToken.settle(poolManager, address(this), a.amount, false);
            noToken.settle(poolManager, address(this), a.amount, false);
        }
        return abi.encode(gained);
    }

    /// @return usdcAmount USDC paid (buy) or received (sell).
    function _swapOutcome(PoolKey memory key, Currency usdc, bool buy, uint256 amount)
        internal
        returns (uint256 usdcAmount)
    {
        bool outcomeIsToken0 = Currency.unwrap(key.currency1) == Currency.unwrap(usdc);
        // Buying the outcome pays USDC in; selling pays the outcome in.
        bool zeroForOne = buy ? !outcomeIsToken0 : outcomeIsToken0;
        BalanceDelta delta = poolManager.swap(
            key,
            SwapParams({
                zeroForOne: zeroForOne,
                amountSpecified: buy ? int256(amount) : -int256(amount),
                sqrtPriceLimitX96: zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
            }),
            ""
        );
        int128 usdcDelta = outcomeIsToken0 ? delta.amount1() : delta.amount0();
        usdcAmount = usdcDelta < 0 ? uint256(uint128(-usdcDelta)) : uint256(uint128(usdcDelta));
    }

    // --- sizing ------------------------------------------------------------

    /// @dev For a full-range pool, the outcome reserve is R = L / sqrt(p), so
    /// after trading q outcome tokens the price is (L / (R -/+ q))^2.
    struct Side {
        uint256 liquidity;
        uint256 reserve;
    }

    function _side(PoolKey memory key, Currency usdc) internal view returns (Side memory side) {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        side.liquidity = poolManager.getLiquidity(key.toId());
        bool outcomeIsToken0 = Currency.unwrap(key.currency1) == Currency.unwrap(usdc);
        side.reserve = outcomeIsToken0
            ? FullMath.mulDiv(side.liquidity, FixedPoint96.Q96, sqrtPriceX96)
            : FullMath.mulDiv(side.liquidity, sqrtPriceX96, FixedPoint96.Q96);
    }

    function _price(Side memory side, uint256 q, bool buy) internal pure returns (uint256) {
        if (side.reserve == 0) return 0;
        uint256 reserve = buy ? side.reserve - q : side.reserve + q;
        return FullMath.mulDiv(side.liquidity * side.liquidity, ONE, reserve * reserve);
    }

    /// @dev Binary search for the q that brings the sum to `target`.
    function _solve(Side memory yes, Side memory no, bool buy, uint256 target) internal pure returns (uint256 q) {
        uint256 low;
        uint256 high = buy
            ? (yes.reserve < no.reserve ? yes.reserve : no.reserve) * 99 / 100
            : (yes.reserve > no.reserve ? yes.reserve : no.reserve) * 10;
        for (uint256 i; i < 64 && low < high; i++) {
            uint256 mid = (low + high + 1) / 2;
            uint256 sum = _price(yes, mid, buy) + _price(no, mid, buy);
            bool notThereYet = buy ? sum <= target : sum >= target;
            if (notThereYet) low = mid;
            else high = mid - 1;
        }
        q = low;
    }
}
