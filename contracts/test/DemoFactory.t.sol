// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";

import {SumoFixture} from "./utils/SumoFixture.sol";
import {SumoHook} from "../src/SumoHook.sol";
import {SumoDemoFactory} from "../src/demo/SumoDemoFactory.sol";
import {DemoArbitrageur} from "../src/demo/DemoArbitrageur.sol";
import {PriceMath} from "../src/libraries/PriceMath.sol";
import {MockBinaryMarket} from "../src/mocks/MockBinaryMarket.sol";

contract DemoFactoryTest is SumoFixture {
    using StateLibrary for IPoolManager;

    SumoDemoFactory factory;
    DemoArbitrageur arbitrageur;
    address presenter = makeAddr("presenter");
    address trader = makeAddr("trader");

    function setUp() public {
        setUpSumo();
        factory = new SumoDemoFactory(hook, usdc);
        arbitrageur = new DemoArbitrageur(poolManager);
    }

    function test_createQuestion_fundsBothPairsEquallyInOneCall() public {
        vm.prank(presenter);
        uint256 gasBefore = gasleft();
        uint256 id = factory.createQuestion("Will the Fed cut rates in December?", 15 minutes);
        uint256 gasUsed = gasBefore - gasleft();

        SumoDemoFactory.Question memory question = factory.question(id);
        assertEq(question.market.question(), "Will the Fed cut rates in December?");
        assertEq(question.market.resolutionTime(), block.timestamp + 15 minutes);
        assertEq(question.creator, presenter);

        SumoHook.PairState memory sumo = hook.pairState(question.market);
        SumoDemoFactory.PlainState memory plain = factory.plainState(id);
        assertApproxEqAbs(sumo.pYes, 0.5e18, ONE_TICK);
        assertApproxEqAbs(plain.pYes, 0.5e18, ONE_TICK);
        assertApproxEqAbs(plain.pNo, 0.5e18, ONE_TICK);
        assertApproxEqRel(sumo.value, 2_000e6, 1e14, "SUMO LP starts with 2,000");
        assertApproxEqRel(plain.value, 2_000e6, 1e14, "plain LP starts with 2,000");
        // Fits comfortably in a 30M-gas block.
        assertLt(gasUsed, 15_000_000);
    }

    function test_createQuestion_rejectsAnEmptyQuestion() public {
        vm.expectRevert(SumoDemoFactory.EmptyQuestion.selector);
        factory.createQuestion("", 15 minutes);
    }

    function test_arbitrageur_closesThePlainGapAndKeepsTheProfit() public {
        uint256 id = factory.createQuestion("Q", 15 minutes);
        SumoDemoFactory.Question memory question = factory.question(id);

        // Buy YES on the plain pair only: YES goes up, NO stays at 0.50.
        _buy(question.plainYesKey, 400e6, 0.9e18);
        SumoDemoFactory.PlainState memory before = factory.plainState(id);
        assertGt(before.pYes + before.pNo, 1.05e18, "plain pair is out of balance");

        uint256 gained = arbitrageur.arb(question.plainYesKey, question.plainNoKey, question.market);

        SumoDemoFactory.PlainState memory afterArb = factory.plainState(id);
        assertGt(gained, 0, "the arbitrageur made money");
        assertApproxEqAbs(afterArb.pYes + afterArb.pNo, 1e18, 0.01e18, "gap closed");
        assertEq(arbitrageur.profit(arbitrageur.pairId(question.plainYesKey, question.plainNoKey)), gained);
    }

    function test_arbitrageur_findsNoGapOnSumo() public {
        uint256 id = factory.createQuestion("Q", 15 minutes);
        SumoDemoFactory.Question memory question = factory.question(id);
        (PoolKey memory yesKey, PoolKey memory noKey) = hook.poolKeys(question.market);

        _buy(yesKey, 400e6, 0.9e18);

        assertEq(arbitrageur.arb(yesKey, noKey, question.market), 0);
    }

    function _buy(PoolKey memory key, uint256 usdcIn, uint256 limitPrice) internal {
        bool outcomeIsToken0 = isOutcomeToken0(key);
        usdc.mint(trader, usdcIn);
        vm.startPrank(trader);
        usdc.approve(address(router), usdcIn);
        router.swapExactIn(key, !outcomeIsToken0, usdcIn, 0, PriceMath.toSqrtPriceX96(limitPrice, outcomeIsToken0));
        vm.stopPrank();
    }
}
