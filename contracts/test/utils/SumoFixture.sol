// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";

import {BaseTest} from "./BaseTest.sol";
import {SumoHook} from "../../src/SumoHook.sol";
import {SumoSwapRouter} from "../../src/SumoSwapRouter.sol";
import {SumoShareDeployer} from "../../src/SumoShare.sol";
import {FeeCurve} from "../../src/libraries/FeeCurve.sol";
import {PriceMath} from "../../src/libraries/PriceMath.sol";
import {MockUSDC} from "../../src/mocks/MockUSDC.sol";
import {MockBinaryMarket} from "../../src/mocks/MockBinaryMarket.sol";

/// Shared setup: a local v4 PoolManager, the SUMO hook at an address with the
/// right permission bits, a swap router, and one registered market at 0.50.
abstract contract SumoFixture is BaseTest {
    using StateLibrary for IPoolManager;

    uint256 constant ONE = 1e18;
    uint256 constant ONE_TICK = 1e14;

    MockUSDC usdc;
    SumoHook hook;
    SumoSwapRouter router;
    MockBinaryMarket market;

    FeeCurve.Params feeParams = FeeCurve.Params({baseFee: 3000, maxFee: 50_000, rampStart: 7 days});

    function setUpSumo() internal {
        deployArtifactsAndLabel();
        usdc = new MockUSDC();
        router = new SumoSwapRouter(poolManager);

        address flags = address(
            uint160(
                Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
                    | Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG
            ) ^ (0x4444 << 144)
        );
        deployCodeTo("SumoHook.sol:SumoHook", abi.encode(poolManager, new SumoShareDeployer()), flags);
        hook = SumoHook(flags);

        market = newMarket(30 days);
        hook.createMarket(market, feeParams, 0.5e18);
    }

    function newMarket(uint256 closesIn) internal returns (MockBinaryMarket) {
        return new MockBinaryMarket(usdc, "Will it rain tomorrow?", uint64(block.timestamp + closesIn), address(this));
    }

    function deposit(address who, uint256 amount) internal returns (uint256 shares) {
        usdc.mint(who, amount);
        vm.startPrank(who);
        usdc.approve(address(hook), amount);
        shares = hook.deposit(market, amount, 0);
        vm.stopPrank();
    }

    /// Buys `outcome` (YES when `yes` is true) with up to `usdcIn`, stopping
    /// at `limitPrice` if it gets there first.
    function buy(address who, bool yes, uint256 usdcIn, uint256 limitPrice) internal returns (uint256 out) {
        PoolKey memory key = poolKey(yes);
        bool outcomeIsToken0 = isOutcomeToken0(key);
        usdc.mint(who, usdcIn);
        vm.startPrank(who);
        usdc.approve(address(router), usdcIn);
        out =
            router.swapExactIn(key, !outcomeIsToken0, usdcIn, 0, PriceMath.toSqrtPriceX96(limitPrice, outcomeIsToken0));
        vm.stopPrank();
    }

    function poolKey(bool yes) internal view returns (PoolKey memory) {
        (PoolKey memory yesKey, PoolKey memory noKey) = hook.poolKeys(market);
        return yes ? yesKey : noKey;
    }

    function price(bool yes) internal view returns (uint256) {
        PoolKey memory key = poolKey(yes);
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        return PriceMath.outcomePrice(sqrtPriceX96, isOutcomeToken0(key));
    }

    function isOutcomeToken0(PoolKey memory key) internal view returns (bool) {
        return Currency.unwrap(key.currency1) == address(usdc);
    }
}
