// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager, SwapParams, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {CustomRevert} from "@uniswap/v4-core/src/libraries/CustomRevert.sol";
import {PoolSwapTest} from "@uniswap/v4-core/src/test/PoolSwapTest.sol";
import {PoolModifyLiquidityTest} from "@uniswap/v4-core/src/test/PoolModifyLiquidityTest.sol";

import {BaseTest} from "./utils/BaseTest.sol";
import {SpikeHook} from "./spike/SpikeHook.sol";
import {PriceMath} from "../src/libraries/PriceMath.sol";
import {MockUSDC} from "../src/mocks/MockUSDC.sol";
import {MockBinaryMarket} from "../src/mocks/MockBinaryMarket.sol";

/// Phase 1 gate (spec/definicion/08_plan-de-trabajo.md): after a swap on the
/// YES pool, the hook moves the NO pool to 1 - p and re-deploys its inventory
/// with split/merge, in the same transaction.
contract SpikeTest is BaseTest {
    using StateLibrary for IPoolManager;

    uint256 constant ONE = 1e18;
    // One tick is a 0.01% move in price.
    uint256 constant ONE_TICK = 1e14;

    MockUSDC usdc;
    MockBinaryMarket market;
    SpikeHook hook;
    PoolSwapTest swapper;

    PoolKey yesKey;
    PoolKey noKey;

    address trader = makeAddr("trader");

    function setUp() public {
        deployArtifactsAndLabel();
        swapper = new PoolSwapTest(poolManager);

        usdc = new MockUSDC();
        market = new MockBinaryMarket(usdc, "Will it rain tomorrow?", uint64(block.timestamp + 1 days), address(this));

        address flags = address(
            uint160(Hooks.AFTER_SWAP_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG)
                ^ (0x4444 << 144)
        );
        deployCodeTo("SpikeHook.sol:SpikeHook", abi.encode(poolManager, market), flags);
        hook = SpikeHook(flags);

        yesKey = _key(address(market.yesToken()));
        noKey = _key(address(market.noToken()));
        poolManager.initialize(yesKey, PriceMath.toSqrtPriceX96(0.5e18, _outcomeIsToken0(yesKey)));
        poolManager.initialize(noKey, PriceMath.toSqrtPriceX96(0.5e18, _outcomeIsToken0(noKey)));
        hook.setPools(yesKey, noKey);

        usdc.mint(address(this), 2_000e6);
        usdc.approve(address(hook), type(uint256).max);
        hook.seed(2_000e6);

        usdc.mint(trader, 10_000e6);
        vm.prank(trader);
        usdc.approve(address(swapper), type(uint256).max);
    }

    function test_spike_rebalance() public {
        assertApproxEqAbs(_price(yesKey) + _price(noKey), ONE, ONE_TICK, "starts at 1");

        _buyOutcomeUpTo(yesKey, 0.7e18);

        uint256 pYes = _price(yesKey);
        uint256 pNo = _price(noKey);
        assertApproxEqAbs(pYes, 0.7e18, 0.001e18, "YES moved to 0.70");
        assertApproxEqAbs(pYes + pNo, ONE, ONE_TICK, "YES + NO = 1 within a tick");
        assertGt(poolManager.getLiquidity(noKey.toId()), 0, "NO pool still has liquidity");
    }

    function test_spike_rebalance_fromNoSide() public {
        _buyOutcomeUpTo(noKey, 0.8e18);

        assertApproxEqAbs(_price(noKey), 0.8e18, 0.001e18, "NO moved to 0.80");
        assertApproxEqAbs(_price(yesKey) + _price(noKey), ONE, ONE_TICK, "YES + NO = 1 within a tick");
    }

    function test_spike_directLiquidityReverts() public {
        PoolModifyLiquidityTest lpRouter = new PoolModifyLiquidityTest(poolManager);
        // Hold and approve both tokens, so the hook is the only reason to fail.
        usdc.mint(address(this), 200e6);
        usdc.approve(address(market), type(uint256).max);
        market.split(100e6);
        usdc.approve(address(lpRouter), type(uint256).max);
        market.yesToken().approve(address(lpRouter), type(uint256).max);

        vm.expectRevert(
            abi.encodeWithSelector(
                CustomRevert.WrappedError.selector,
                address(hook),
                IHooks.beforeAddLiquidity.selector,
                abi.encodeWithSelector(SpikeHook.OnlyHookLiquidity.selector),
                abi.encodeWithSelector(Hooks.HookCallFailed.selector)
            )
        );
        lpRouter.modifyLiquidity(
            yesKey,
            ModifyLiquidityParams({
                tickLower: TickMath.minUsableTick(60),
                tickUpper: TickMath.maxUsableTick(60),
                liquidityDelta: 1e6,
                salt: 0
            }),
            ""
        );
    }

    /// A swap against a pool with no liquidity moves the price to the limit
    /// without exchanging tokens: the primitive the rebalance relies on.
    function test_spike_zeroLiquiditySwapMovesPriceOnly() public {
        PoolKey memory empty = PoolKey(yesKey.currency0, yesKey.currency1, 500, 10, IHooks(address(0)));
        poolManager.initialize(empty, PriceMath.toSqrtPriceX96(0.5e18, _outcomeIsToken0(empty)));
        uint160 target = PriceMath.toSqrtPriceX96(0.3e18, _outcomeIsToken0(empty));
        (uint160 current,,,) = poolManager.getSlot0(empty.toId());

        vm.prank(trader);
        BalanceDelta delta = swapper.swap(
            empty,
            SwapParams({zeroForOne: target < current, amountSpecified: -1, sqrtPriceLimitX96: target}),
            PoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false}),
            ""
        );

        (uint160 moved,,,) = poolManager.getSlot0(empty.toId());
        assertEq(moved, target, "price at the limit");
        assertEq(delta.amount0(), 0, "no token0 exchanged");
        assertEq(delta.amount1(), 0, "no token1 exchanged");
    }

    function _buyOutcomeUpTo(PoolKey memory key, uint256 targetPrice) internal {
        bool outcomeIsToken0 = _outcomeIsToken0(key);
        // Buying the outcome means paying USDC: token1 -> token0 when the
        // outcome is token0, and token0 -> token1 otherwise.
        vm.prank(trader);
        swapper.swap(
            key,
            SwapParams({
                zeroForOne: !outcomeIsToken0,
                amountSpecified: -5_000e6,
                sqrtPriceLimitX96: PriceMath.toSqrtPriceX96(targetPrice, outcomeIsToken0)
            }),
            PoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false}),
            ""
        );
    }

    function _price(PoolKey memory key) internal view returns (uint256) {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        return PriceMath.outcomePrice(sqrtPriceX96, _outcomeIsToken0(key));
    }

    function _key(address outcome) internal view returns (PoolKey memory) {
        (address token0, address token1) = outcome < address(usdc) ? (outcome, address(usdc)) : (address(usdc), outcome);
        return PoolKey(Currency.wrap(token0), Currency.wrap(token1), 3000, 60, IHooks(address(hook)));
    }

    function _outcomeIsToken0(PoolKey memory key) internal view returns (bool) {
        return Currency.unwrap(key.currency1) == address(usdc);
    }
}
