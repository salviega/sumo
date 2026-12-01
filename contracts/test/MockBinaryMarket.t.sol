// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {MockUSDC} from "../src/mocks/MockUSDC.sol";
import {MockBinaryMarket} from "../src/mocks/MockBinaryMarket.sol";
import {OutcomeToken} from "../src/mocks/OutcomeToken.sol";

contract MockBinaryMarketTest is Test {
    MockUSDC usdc;
    MockBinaryMarket market;

    address resolver = makeAddr("resolver");
    address alice = makeAddr("alice");
    uint64 resolutionTime;

    function setUp() public {
        usdc = new MockUSDC();
        resolutionTime = uint64(block.timestamp + 1 days);
        market = new MockBinaryMarket(usdc, "Will it rain tomorrow?", resolutionTime, resolver);

        usdc.mint(alice, 1_000e6);
        vm.prank(alice);
        usdc.approve(address(market), type(uint256).max);
    }

    function test_decimalsAreSix() public view {
        assertEq(usdc.decimals(), 6);
        assertEq(market.yesToken().balanceOf(alice), 0);
        assertEq(MockUSDC(address(market.yesToken())).decimals(), 6);
        assertEq(MockUSDC(address(market.noToken())).decimals(), 6);
    }

    function test_split_mintsOneYesAndOneNoPerCollateral() public {
        vm.prank(alice);
        market.split(100e6);

        assertEq(market.yesToken().balanceOf(alice), 100e6);
        assertEq(market.noToken().balanceOf(alice), 100e6);
        assertEq(usdc.balanceOf(alice), 900e6);
        assertEq(usdc.balanceOf(address(market)), 100e6);
    }

    function test_merge_returnsCollateral() public {
        vm.startPrank(alice);
        market.split(100e6);
        market.merge(40e6);
        vm.stopPrank();

        assertEq(market.yesToken().balanceOf(alice), 60e6);
        assertEq(market.noToken().balanceOf(alice), 60e6);
        assertEq(usdc.balanceOf(alice), 940e6);
        assertEq(usdc.balanceOf(address(market)), 60e6);
    }

    function test_merge_revertsWithoutBothSides() public {
        vm.startPrank(alice);
        market.split(100e6);
        market.yesToken().transfer(resolver, 1);
        vm.expectRevert();
        market.merge(100e6);
        vm.stopPrank();
    }

    function test_outcomeTokens_onlyMarketMints() public {
        OutcomeToken yes = OutcomeToken(address(market.yesToken()));
        vm.expectRevert(OutcomeToken.NotMarket.selector);
        yes.mint(alice, 1);
    }

    function test_resolve_onlyResolverAfterTime() public {
        vm.prank(resolver);
        vm.expectRevert(MockBinaryMarket.TooEarly.selector);
        market.resolve(true);

        vm.warp(resolutionTime);
        vm.prank(alice);
        vm.expectRevert(MockBinaryMarket.NotResolver.selector);
        market.resolve(true);

        vm.prank(resolver);
        market.resolve(true);
        assertTrue(market.resolved());
        assertTrue(market.yesWon());

        vm.prank(resolver);
        vm.expectRevert(MockBinaryMarket.AlreadyResolved.selector);
        market.resolve(false);
    }

    function test_split_revertsAfterResolution() public {
        vm.warp(resolutionTime);
        vm.prank(resolver);
        market.resolve(false);

        vm.prank(alice);
        vm.expectRevert(MockBinaryMarket.AlreadyResolved.selector);
        market.split(1e6);
    }
}
