// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {BaseHook} from "@openzeppelin/uniswap-hooks/src/base/BaseHook.sol";
import {CurrencySettler} from "@openzeppelin/uniswap-hooks/src/utils/CurrencySettler.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager, SwapParams, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId} from "@uniswap/v4-core/src/types/PoolId.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {TransientStateLibrary} from "@uniswap/v4-core/src/libraries/TransientStateLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {LiquidityAmounts} from "@uniswap/v4-periphery/src/libraries/LiquidityAmounts.sol";

import {IBinaryMarket} from "../../src/interfaces/IBinaryMarket.sol";
import {PriceMath} from "../../src/libraries/PriceMath.sol";

/// @notice Phase 1 spike: the least code that proves the rebalance works
/// inside afterSwap. No fees, no shares, no states. Not deployed anywhere.
contract SpikeHook is BaseHook, IUnlockCallback {
    using StateLibrary for IPoolManager;
    using TransientStateLibrary for IPoolManager;
    using CurrencySettler for Currency;
    using SafeERC20 for IERC20;

    error OnlyHookLiquidity();

    uint256 internal constant ONE = 1e18;
    int24 internal constant TICK_SPACING = 60;

    IBinaryMarket public immutable market;
    Currency public immutable usdc;
    Currency public immutable yes;
    Currency public immutable no;

    PoolKey public yesKey;
    PoolKey public noKey;
    mapping(PoolId => uint128) public liquidityOf;

    constructor(IPoolManager poolManager_, IBinaryMarket market_) BaseHook(poolManager_) {
        market = market_;
        usdc = Currency.wrap(address(market_.collateral()));
        yes = Currency.wrap(address(market_.yesToken()));
        no = Currency.wrap(address(market_.noToken()));
        market_.collateral().forceApprove(address(market_), type(uint256).max);
    }

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: true,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: true,
            afterRemoveLiquidity: false,
            beforeSwap: false,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    function setPools(PoolKey calldata yesKey_, PoolKey calldata noKey_) external {
        yesKey = yesKey_;
        noKey = noKey_;
    }

    /// @notice Splits half of `amount` into YES + NO and puts both halves in
    /// their pools at the current price (0.50 in the spike).
    function seed(uint256 amount) external {
        IERC20(Currency.unwrap(usdc)).safeTransferFrom(msg.sender, address(this), amount);
        poolManager.unlock(abi.encode(amount));
    }

    function unlockCallback(bytes calldata data) external onlyPoolManager returns (bytes memory) {
        uint256 amount = abi.decode(data, (uint256));
        market.split(amount / 2);
        _addLiquidity(yesKey, amount / 2, amount / 4);
        _addLiquidity(noKey, amount / 2, amount / 4);
        _settleAll();
        return "";
    }

    function _beforeAddLiquidity(address sender, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        internal
        view
        override
        returns (bytes4)
    {
        if (sender != address(this)) revert OnlyHookLiquidity();
        return this.beforeAddLiquidity.selector;
    }

    function _beforeRemoveLiquidity(address sender, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        internal
        view
        override
        returns (bytes4)
    {
        if (sender != address(this)) revert OnlyHookLiquidity();
        return this.beforeRemoveLiquidity.selector;
    }

    /// @dev The PoolManager skips a hook's callbacks when the hook itself is
    /// the caller (Hooks.noSelfCall), so the operations below on the sibling
    /// pool never trigger another rebalance.
    function _afterSwap(address, PoolKey calldata key, SwapParams calldata, BalanceDelta, bytes calldata)
        internal
        override
        returns (bytes4, int128)
    {
        _rebalance(key);
        return (this.afterSwap.selector, 0);
    }

    function _rebalance(PoolKey calldata key) internal {
        bool fromYes = PoolId.unwrap(key.toId()) == PoolId.unwrap(yesKey.toId());
        PoolKey memory sibling = fromYes ? noKey : yesKey;
        Currency siblingOutcome = fromYes ? no : yes;
        Currency otherOutcome = fromYes ? yes : no;

        uint256 target = ONE - _price(key);

        // 1. Pull all of the hook's liquidity out of the sibling pool.
        uint128 liquidity = liquidityOf[sibling.toId()];
        if (liquidity > 0) {
            poolManager.modifyLiquidity(
                sibling,
                ModifyLiquidityParams({
                    tickLower: TickMath.minUsableTick(TICK_SPACING),
                    tickUpper: TickMath.maxUsableTick(TICK_SPACING),
                    liquidityDelta: -int256(uint256(liquidity)),
                    salt: 0
                }),
                ""
            );
            liquidityOf[sibling.toId()] = 0;
        }

        // 2. With no liquidity left, a 1-wei swap moves the price to the limit
        // without exchanging tokens.
        uint160 targetSqrtPrice = PriceMath.toSqrtPriceX96(target, _outcomeIsToken0(sibling));
        (uint160 current,,,) = poolManager.getSlot0(sibling.toId());
        if (current != targetSqrtPrice) {
            poolManager.swap(
                sibling,
                SwapParams({
                    zeroForOne: targetSqrtPrice < current,
                    amountSpecified: -1,
                    sqrtPriceLimitX96: targetSqrtPrice
                }),
                ""
            );
        }

        // 3. Take the withdrawn tokens and rebalance them with split/merge so
        // outcome and USDC have equal value at the new price.
        _takeAll();
        uint256 outcomeBalance = siblingOutcome.balanceOfSelf();
        uint256 usdcBalance = usdc.balanceOfSelf();
        uint256 outcomeValue = outcomeBalance * target / ONE;
        if (usdcBalance > outcomeValue) {
            // split s: outcome + s, usdc - s  =>  (outcome + s) * t = usdc - s
            uint256 toSplit = (usdcBalance - outcomeValue) * ONE / (ONE + target);
            market.split(toSplit);
        } else if (outcomeValue > usdcBalance) {
            // merge m: outcome - m, usdc + m  =>  (outcome - m) * t = usdc + m
            uint256 toMerge = (outcomeValue - usdcBalance) * ONE / (ONE + target);
            uint256 otherBalance = otherOutcome.balanceOfSelf();
            if (toMerge > otherBalance) toMerge = otherBalance;
            if (toMerge > 0) market.merge(toMerge);
        }

        // 4. Put it back at the new price.
        _addLiquidity(sibling, siblingOutcome.balanceOfSelf(), usdc.balanceOfSelf());
        _settleAll();
    }

    function _addLiquidity(PoolKey memory key, uint256 outcomeAmount, uint256 usdcAmount) internal {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        bool outcomeIsToken0 = _outcomeIsToken0(key);
        int24 tickLower = TickMath.minUsableTick(TICK_SPACING);
        int24 tickUpper = TickMath.maxUsableTick(TICK_SPACING);
        uint128 liquidity = LiquidityAmounts.getLiquidityForAmounts(
            sqrtPriceX96,
            TickMath.getSqrtPriceAtTick(tickLower),
            TickMath.getSqrtPriceAtTick(tickUpper),
            outcomeIsToken0 ? outcomeAmount : usdcAmount,
            outcomeIsToken0 ? usdcAmount : outcomeAmount
        );
        if (liquidity == 0) return;
        poolManager.modifyLiquidity(
            key,
            ModifyLiquidityParams({
                tickLower: tickLower,
                tickUpper: tickUpper,
                liquidityDelta: int256(uint256(liquidity)),
                salt: 0
            }),
            ""
        );
        liquidityOf[key.toId()] += liquidity;
    }

    function _takeAll() internal {
        _take(usdc);
        _take(yes);
        _take(no);
    }

    function _take(Currency currency) internal {
        int256 delta = poolManager.currencyDelta(address(this), currency);
        if (delta > 0) currency.take(poolManager, address(this), uint256(delta), false);
    }

    function _settleAll() internal {
        _settle(usdc);
        _settle(yes);
        _settle(no);
    }

    function _settle(Currency currency) internal {
        int256 delta = poolManager.currencyDelta(address(this), currency);
        if (delta < 0) currency.settle(poolManager, address(this), uint256(-delta), false);
        else if (delta > 0) currency.take(poolManager, address(this), uint256(delta), false);
    }

    function _price(PoolKey memory key) internal view returns (uint256) {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        return PriceMath.outcomePrice(sqrtPriceX96, _outcomeIsToken0(key));
    }

    function _outcomeIsToken0(PoolKey memory key) internal view returns (bool) {
        return Currency.unwrap(key.currency1) == Currency.unwrap(usdc);
    }
}
