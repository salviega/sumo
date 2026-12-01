// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {SumoFixture} from "./utils/SumoFixture.sol";
import {SumoHook} from "../src/SumoHook.sol";
import {SumoSwapRouter} from "../src/SumoSwapRouter.sol";
import {PriceMath} from "../src/libraries/PriceMath.sol";
import {MockUSDC} from "../src/mocks/MockUSDC.sol";
import {MockBinaryMarket} from "../src/mocks/MockBinaryMarket.sol";

/// Random swaps (buy and sell, both sides), deposits, withdrawals and time
/// passing, from three LPs and one trader.
contract SumoHandler is Test {
    using StateLibrary for IPoolManager;

    IPoolManager poolManager;
    SumoHook hook;
    SumoSwapRouter router;
    MockUSDC usdc;
    MockBinaryMarket market;
    address trader = makeAddr("handler-trader");
    address[3] lps = [makeAddr("lp-0"), makeAddr("lp-1"), makeAddr("lp-2")];

    uint256 public swaps;
    uint256 public withdrawals;

    constructor(IPoolManager poolManager_, SumoHook hook_, SumoSwapRouter router_, MockBinaryMarket market_) {
        poolManager = poolManager_;
        hook = hook_;
        router = router_;
        market = market_;
        usdc = MockUSDC(address(market_.collateral()));

        vm.startPrank(trader);
        usdc.approve(address(router), type(uint256).max);
        market.yesToken().approve(address(router), type(uint256).max);
        market.noToken().approve(address(router), type(uint256).max);
        vm.stopPrank();
        for (uint256 i; i < 3; i++) {
            vm.prank(lps[i]);
            usdc.approve(address(hook), type(uint256).max);
        }
    }

    function buy(bool yes, uint256 amount) external {
        amount = bound(amount, 1e6, 2_000e6);
        PoolKey memory key = _key(yes);
        bool outcomeIsToken0 = _outcomeIsToken0(key);
        if (_price(key, outcomeIsToken0) >= 0.975e18) return; // already at the limit
        usdc.mint(trader, amount);
        vm.prank(trader);
        router.swapExactIn(key, !outcomeIsToken0, amount, 0, PriceMath.toSqrtPriceX96(0.98e18, outcomeIsToken0));
        swaps++;
    }

    function sell(bool yes, uint256 amount) external {
        PoolKey memory key = _key(yes);
        IERC20 outcome = yes ? market.yesToken() : market.noToken();
        uint256 balance = outcome.balanceOf(trader);
        if (balance < 1e6) return;
        amount = bound(amount, 1e6, balance);
        bool outcomeIsToken0 = _outcomeIsToken0(key);
        if (_price(key, outcomeIsToken0) <= 0.025e18) return; // already at the floor
        vm.prank(trader);
        router.swapExactIn(key, outcomeIsToken0, amount, 0, PriceMath.toSqrtPriceX96(0.02e18, outcomeIsToken0));
        swaps++;
    }

    function deposit(uint256 lpIndex, uint256 amount) external {
        address lp = lps[lpIndex % 3];
        amount = bound(amount, 1e6, 5_000e6);
        usdc.mint(lp, amount);
        vm.prank(lp);
        hook.deposit(market, amount, 0);
    }

    function withdraw(uint256 lpIndex, uint256 percent) external {
        address lp = lps[lpIndex % 3];
        uint256 shares = IERC20(address(hook.shareToken(market))).balanceOf(lp) * bound(percent, 1, 100) / 100;
        if (shares == 0) return;
        vm.prank(lp);
        hook.withdraw(market, shares, 0);
        withdrawals++;
    }

    function wait(uint256 seconds_) external {
        vm.warp(block.timestamp + bound(seconds_, 1, 6 hours));
    }

    function lp(uint256 i) external view returns (address) {
        return lps[i];
    }

    function _key(bool yes) internal view returns (PoolKey memory) {
        (PoolKey memory yesKey, PoolKey memory noKey) = hook.poolKeys(market);
        return yes ? yesKey : noKey;
    }

    function _outcomeIsToken0(PoolKey memory key) internal view returns (bool) {
        return Currency.unwrap(key.currency1) == address(usdc);
    }

    function _price(PoolKey memory key, bool outcomeIsToken0) internal view returns (uint256) {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        return PriceMath.outcomePrice(sqrtPriceX96, outcomeIsToken0);
    }
}

/// The two promises SUMO cannot break (spec 05 §5): YES + NO = 1 after every
/// swap, and the hook can always pay out what the LPs own.
/// forge-config: default.invariant.fail-on-revert = true
contract InvariantsTest is StdInvariant, SumoFixture {
    SumoHandler handler;

    function setUp() public {
        setUpSumo();
        // Long enough that six-hour waits never reach resolution in a run.
        market = newMarket(3650 days);
        hook.createMarket(market, feeParams, 0.5e18);

        handler = new SumoHandler(poolManager, hook, router, market);
        address seed = makeAddr("seed-lp");
        usdc.mint(seed, 2_000e6);
        vm.startPrank(seed);
        usdc.approve(address(hook), 2_000e6);
        hook.deposit(market, 2_000e6, 0);
        vm.stopPrank();

        targetContract(address(handler));
        bytes4[] memory selectors = new bytes4[](5);
        selectors[0] = SumoHandler.buy.selector;
        selectors[1] = SumoHandler.sell.selector;
        selectors[2] = SumoHandler.deposit.selector;
        selectors[3] = SumoHandler.withdraw.selector;
        selectors[4] = SumoHandler.wait.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
    }

    /// Invariant 1: the pair always sums to 1, within one tick.
    function invariant_pairSumsToOne() public view {
        SumoHook.PairState memory state = hook.pairState(market);
        assertApproxEqAbs(state.pYes + state.pNo, ONE, ONE_TICK);
    }

    /// Invariant 2: every token the pair counts as idle is in the hook.
    function invariant_idleBalancesAreBacked() public view {
        (uint256 idleUsdc, uint256 idleYes, uint256 idleNo) = hook.idleBalances(market);
        assertGe(usdc.balanceOf(address(hook)), idleUsdc, "USDC");
        assertGe(market.yesToken().balanceOf(address(hook)), idleYes, "YES");
        assertGe(market.noToken().balanceOf(address(hook)), idleNo, "NO");
    }

    /// Invariant 2, end to end: every LP can withdraw everything, and what
    /// they get is no more than the pair was worth.
    function afterInvariant() public {
        SumoHook.PairState memory before = hook.pairState(market);
        uint256 paidOut;
        address[4] memory holders = [handler.lp(0), handler.lp(1), handler.lp(2), makeAddr("seed-lp")];
        for (uint256 i; i < holders.length; i++) {
            uint256 shares = IERC20(address(hook.shareToken(market))).balanceOf(holders[i]);
            if (shares == 0) continue;
            vm.prank(holders[i]);
            (uint256 usdcOut, uint256 yesOut, uint256 noOut) = hook.withdraw(market, shares, 0);
            paidOut += usdcOut + yesOut * before.pYes / ONE + noOut * before.pNo / ONE;
        }
        assertEq(hook.pairState(market).totalShares, 0, "all shares burned");
        // One part in a million covers rounding in the valuation.
        assertLe(paidOut, before.value + before.value / 1e6, "nobody takes more than the pair held");
    }
}
