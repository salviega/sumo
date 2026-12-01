// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {console2} from "forge-std/console2.sol";

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";

import {SumoFixture} from "./utils/SumoFixture.sol";
import {SumoHook} from "../src/SumoHook.sol";
import {SumoDemoFactory} from "../src/demo/SumoDemoFactory.sol";
import {DemoArbitrageur} from "../src/demo/DemoArbitrageur.sol";
import {PriceMath} from "../src/libraries/PriceMath.sol";
import {MockBinaryMarket} from "../src/mocks/MockBinaryMarket.sol";

/// The pitch scenario (spec 01): each LP starts with 2,000 USDC at 0.50,
/// news moves YES to 0.95, and the same trades hit a SUMO pair and a plain
/// pair. This is the script the demo bots run (spec 04 §4.2).
contract ComparisonTest is SumoFixture {
    using StateLibrary for IPoolManager;

    SumoDemoFactory factory;
    DemoArbitrageur arbitrageur;
    address trader = makeAddr("trader");

    MockBinaryMarket demo;
    PoolKey sumoYes;
    PoolKey sumoNo;
    PoolKey plainYes;
    PoolKey plainNo;

    function setUp() public {
        setUpSumo();
        factory = new SumoDemoFactory(hook, usdc);
        arbitrageur = new DemoArbitrageur(poolManager);

        uint256 id = factory.createQuestion("Will the Fed cut rates in December?", 15 minutes);
        SumoDemoFactory.Question memory question = factory.question(id);
        demo = question.market;
        (sumoYes, sumoNo) = hook.poolKeys(demo);
        (plainYes, plainNo) = (question.plainYesKey, question.plainNoKey);

        usdc.mint(trader, 1_000_000e6);
        vm.prank(trader);
        usdc.approve(address(router), type(uint256).max);
    }

    function test_comparison_newsMovesYesTo95() public {
        // Noise before the news: small buys on both sides.
        uint256[6] memory before = [uint256(40e6), 25e6, 60e6, 30e6, 50e6, 20e6];
        for (uint256 i; i < before.length; i++) {
            _step(i % 2 == 0, before[i], 0.9e18);
        }

        // The news: an informed trader buys YES up to 0.95.
        _step(true, 100_000e6, 0.95e18);
        assertApproxEqAbs(hook.pairState(demo).pYes, 0.95e18, 0.005e18, "news moved SUMO YES to 0.95");

        // Noise after the news.
        uint256[6] memory afterNews = [uint256(30e6), 15e6, 45e6, 10e6, 35e6, 20e6];
        for (uint256 i; i < afterNews.length; i++) {
            _step(i % 2 == 0, afterNews[i], 0.97e18);
        }

        SumoHook.PairState memory sumo = hook.pairState(demo);
        SumoDemoFactory.PlainState memory plain = factory.plainState(0);
        uint256 arbPlain = arbitrageur.profit(arbitrageur.pairId(plainYes, plainNo));
        uint256 arbSumo = arbitrageur.profit(arbitrageur.pairId(sumoYes, sumoNo));

        // Both LPs valued at the same prices: SUMO's, which sum to 1.
        uint256 plainAtSumoPrices = plain.usdc + plain.yes * sumo.pYes / ONE + plain.no * sumo.pNo / ONE;
        // And at resolution, if the news was right.
        uint256 sumoIfYes = sumo.usdc + sumo.yes;
        uint256 plainIfYes = plain.usdc + plain.yes;

        console2.log("YES price  SUMO / plain (1e18):", sumo.pYes, plain.pYes);
        console2.log("YES + NO   SUMO / plain (1e18):", sumo.pYes + sumo.pNo, plain.pYes + plain.pNo);
        console2.log("taken by arbitrage  SUMO / plain:", arbSumo, arbPlain);
        console2.log("LP value at SUMO prices  SUMO / plain:", sumo.value, plainAtSumoPrices);
        console2.log("LP value if YES wins     SUMO / plain:", sumoIfYes, plainIfYes);
        console2.log("LP value if NO wins      SUMO / plain:", sumo.usdc + sumo.no, plain.usdc + plain.no);

        assertApproxEqAbs(sumo.pYes + sumo.pNo, ONE, ONE_TICK, "SUMO pair sums to 1");
        assertEq(arbSumo, 0, "no arbitrage on SUMO");
        assertGt(arbPlain, 0, "arbitrage drained the plain pair");
        assertGt(sumo.value, plainAtSumoPrices, "SUMO LP ahead at the same prices");
        assertGt(sumoIfYes, plainIfYes, "SUMO LP ahead if the news was right");
    }

    /// One trade, the same on both pairs, then the arbitrageur on both, then
    /// a minute passes (the fee ramps during the last 10 minutes).
    function _step(bool yes, uint256 usdcIn, uint256 limitPrice) internal {
        _buy(yes ? sumoYes : sumoNo, usdcIn, limitPrice);
        _buy(yes ? plainYes : plainNo, usdcIn, limitPrice);
        arbitrageur.arb(sumoYes, sumoNo, demo);
        arbitrageur.arb(plainYes, plainNo, demo);
        vm.warp(block.timestamp + 1 minutes);
    }

    function _buy(PoolKey memory key, uint256 usdcIn, uint256 limitPrice) internal {
        bool outcomeIsToken0 = isOutcomeToken0(key);
        // Never ask for a limit the pool has already passed.
        if (_currentPrice(key, outcomeIsToken0) >= limitPrice) return;
        vm.prank(trader);
        router.swapExactIn(key, !outcomeIsToken0, usdcIn, 0, PriceMath.toSqrtPriceX96(limitPrice, outcomeIsToken0));
    }

    function _currentPrice(PoolKey memory key, bool outcomeIsToken0) internal view returns (uint256) {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        return PriceMath.outcomePrice(sqrtPriceX96, outcomeIsToken0);
    }
}
