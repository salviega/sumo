// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {CustomRevert} from "@uniswap/v4-core/src/libraries/CustomRevert.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {PoolModifyLiquidityTest} from "@uniswap/v4-core/src/test/PoolModifyLiquidityTest.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {SumoFixture} from "./utils/SumoFixture.sol";
import {SumoHook} from "../src/SumoHook.sol";
import {FeeCurve} from "../src/libraries/FeeCurve.sol";
import {PriceMath} from "../src/libraries/PriceMath.sol";
import {MockBinaryMarket} from "../src/mocks/MockBinaryMarket.sol";

contract SumoHookTest is SumoFixture {
    using StateLibrary for IPoolManager;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address trader = makeAddr("trader");

    function setUp() public {
        setUpSumo();
    }

    // --- createMarket ---------------------------------------------------

    function test_createMarket_initializesBothPoolsAtThePrice() public view {
        assertApproxEqAbs(price(true), 0.5e18, ONE_TICK);
        assertApproxEqAbs(price(false), 0.5e18, ONE_TICK);
        assertEq(uint8(hook.status(market)), uint8(SumoHook.Status.Active));
    }

    function test_createMarket_revertsForAnAlreadyRegisteredMarket() public {
        vm.expectRevert(SumoHook.MarketAlreadyRegistered.selector);
        hook.createMarket(market, feeParams, 0.5e18);
    }

    function test_createMarket_revertsWithInvalidParams() public {
        MockBinaryMarket other = newMarket(30 days);

        vm.expectRevert(FeeCurve.InvalidFeeParams.selector);
        hook.createMarket(other, FeeCurve.Params({baseFee: 60_000, maxFee: 50_000, rampStart: 1 days}), 0.5e18);

        vm.expectRevert(SumoHook.PriceOutOfBounds.selector);
        hook.createMarket(other, feeParams, 0.995e18);

        MockBinaryMarket closed = newMarket(0);
        vm.expectRevert(SumoHook.MarketNotActive.selector);
        hook.createMarket(closed, feeParams, 0.5e18);
    }

    function test_onlyTheHookInitializesItsPools() public {
        PoolKey memory key = poolKey(true);
        key.tickSpacing = 10; // a new pool on the same hook
        vm.expectRevert(
            abi.encodeWithSelector(
                CustomRevert.WrappedError.selector,
                address(hook),
                IHooks.beforeInitialize.selector,
                abi.encodeWithSelector(SumoHook.OnlyHookInitializes.selector),
                abi.encodeWithSelector(Hooks.HookCallFailed.selector)
            )
        );
        poolManager.initialize(key, PriceMath.toSqrtPriceX96(0.5e18, isOutcomeToken0(key)));
    }

    // --- deposit --------------------------------------------------------

    function test_deposit_firstDepositorGetsOneSharePerUsdc() public {
        uint256 shares = deposit(alice, 2_000e6);

        SumoHook.PairState memory state = hook.pairState(market);
        assertEq(shares, 2_000e6);
        assertEq(state.totalShares, 2_000e6);
        assertApproxEqRel(state.value, 2_000e6, 1e14, "value equals the deposit");
        assertGt(poolManager.getLiquidity(poolKey(true).toId()), 0);
        assertGt(poolManager.getLiquidity(poolKey(false).toId()), 0);
    }

    function test_deposit_laterDepositorPaysTheCurrentShareValue() public {
        deposit(alice, 2_000e6);
        buy(trader, true, 300e6, 0.7e18);

        SumoHook.PairState memory before = hook.pairState(market);
        uint256 shares = deposit(bob, 1_000e6);

        assertApproxEqRel(shares, 1_000e6 * before.totalShares / before.value, 1e14);
    }

    function test_deposit_revertsAfterClose() public {
        vm.warp(market.resolutionTime());
        usdc.mint(alice, 1e6);
        vm.startPrank(alice);
        usdc.approve(address(hook), 1e6);
        vm.expectRevert(SumoHook.MarketNotActive.selector);
        hook.deposit(market, 1e6, 0);
        vm.stopPrank();
    }

    // --- swaps ----------------------------------------------------------

    function test_swap_keepsThePairSummingToOne() public {
        deposit(alice, 2_000e6);

        buy(trader, true, 5_000e6, 0.7e18);
        assertApproxEqAbs(price(true), 0.7e18, 0.001e18);
        assertApproxEqAbs(price(true) + price(false), ONE, ONE_TICK);

        buy(trader, false, 5_000e6, 0.6e18);
        assertApproxEqAbs(price(false), 0.6e18, 0.001e18);
        assertApproxEqAbs(price(true) + price(false), ONE, ONE_TICK);

        assertEq(hook.pairState(market).swapCount, 2);
    }

    function test_swap_chargesTheFeeOfTheMoment() public {
        deposit(alice, 2_000e6);
        PoolKey memory key = poolKey(true);
        usdc.mint(trader, 20e6);
        vm.prank(trader);
        usdc.approve(address(router), 20e6);

        vm.expectEmit(address(hook));
        emit SumoHook.FeeCharged(market, key.toId(), 3000);
        vm.prank(trader);
        router.swapExactIn(key, !isOutcomeToken0(key), 10e6, 0, 0);

        uint256 nearClose = market.resolutionTime() - 1 hours;
        vm.warp(nearClose);
        uint24 expected = FeeCurve.fee(feeParams, market.resolutionTime(), nearClose);
        assertGt(expected, 40_000);
        vm.expectEmit(address(hook));
        emit SumoHook.FeeCharged(market, key.toId(), expected);
        vm.prank(trader);
        router.swapExactIn(key, !isOutcomeToken0(key), 10e6, 0, 0);
    }

    function test_swap_revertsAfterResolutionTime() public {
        deposit(alice, 2_000e6);
        vm.warp(market.resolutionTime());

        usdc.mint(trader, 10e6);
        vm.startPrank(trader);
        usdc.approve(address(router), 10e6);
        PoolKey memory key = poolKey(true);
        vm.expectRevert(
            abi.encodeWithSelector(
                CustomRevert.WrappedError.selector,
                address(hook),
                IHooks.beforeSwap.selector,
                abi.encodeWithSelector(SumoHook.MarketNotActive.selector),
                abi.encodeWithSelector(Hooks.HookCallFailed.selector)
            )
        );
        router.swapExactIn(key, !isOutcomeToken0(key), 10e6, 0, 0);
        vm.stopPrank();
    }

    function test_swap_revertsBeyondThePriceBounds() public {
        deposit(alice, 2_000e6);

        usdc.mint(trader, 5_000e6);
        vm.startPrank(trader);
        usdc.approve(address(router), 5_000e6);
        PoolKey memory key = poolKey(true);
        vm.expectRevert(
            abi.encodeWithSelector(
                CustomRevert.WrappedError.selector,
                address(hook),
                IHooks.afterSwap.selector,
                abi.encodeWithSelector(SumoHook.PriceOutOfBounds.selector),
                abi.encodeWithSelector(Hooks.HookCallFailed.selector)
            )
        );
        router.swapExactIn(
            key, !isOutcomeToken0(key), 5_000e6, 0, PriceMath.toSqrtPriceX96(0.995e18, isOutcomeToken0(key))
        );
        vm.stopPrank();
    }

    // --- withdraw -------------------------------------------------------

    function test_withdraw_returnsTheDepositWhenNothingTraded() public {
        uint256 shares = deposit(alice, 2_000e6);

        vm.prank(alice);
        (uint256 usdcOut, uint256 yesOut, uint256 noOut) = hook.withdraw(market, shares, 0);

        // At 0.50 every YES/NO pair merges back, so almost everything is USDC.
        uint256 valueOut = usdcOut + (yesOut + noOut) / 2;
        assertApproxEqAbs(valueOut, 2_000e6, 10, "gets the deposit back");
        assertEq(hook.pairState(market).totalShares, 0);
        assertEq(usdc.balanceOf(alice), usdcOut);
    }

    function test_withdraw_paysTheShareOfValueAfterTrading() public {
        deposit(alice, 2_000e6);
        uint256 bobShares = deposit(bob, 2_000e6);
        buy(trader, true, 5_000e6, 0.8e18);

        SumoHook.PairState memory before = hook.pairState(market);
        vm.prank(bob);
        (uint256 usdcOut, uint256 yesOut, uint256 noOut) = hook.withdraw(market, bobShares, 0);

        uint256 valueOut = usdcOut + yesOut * price(true) / ONE + noOut * price(false) / ONE;
        assertApproxEqRel(valueOut, before.value / 2, 1e15, "half of the pair's value");
        assertEq(IERC20(address(hook.shareToken(market))).balanceOf(bob), 0);
    }

    function test_withdraw_revertsForMoreThanOwned() public {
        uint256 shares = deposit(alice, 2_000e6);
        deposit(bob, 2_000e6);

        vm.prank(alice);
        vm.expectRevert();
        hook.withdraw(market, shares + 1, 0);
    }

    function test_withdraw_worksAfterClose() public {
        uint256 shares = deposit(alice, 2_000e6);
        vm.warp(market.resolutionTime());
        assertEq(uint8(hook.status(market)), uint8(SumoHook.Status.Closed));

        vm.prank(alice);
        (uint256 usdcOut,,) = hook.withdraw(market, shares, 0);
        assertGt(usdcOut, 0);
    }

    // --- access ---------------------------------------------------------

    function test_directLiquidityReverts() public {
        PoolModifyLiquidityTest lpRouter = new PoolModifyLiquidityTest(poolManager);
        PoolKey memory key = poolKey(true);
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
                abi.encodeWithSelector(SumoHook.OnlyHookLiquidity.selector),
                abi.encodeWithSelector(Hooks.HookCallFailed.selector)
            )
        );
        lpRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({
                tickLower: TickMath.minUsableTick(60),
                tickUpper: TickMath.maxUsableTick(60),
                liquidityDelta: 1e6,
                salt: 0
            }),
            ""
        );
    }
}
