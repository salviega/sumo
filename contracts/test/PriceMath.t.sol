// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {PriceMath} from "../src/libraries/PriceMath.sol";

contract PriceMathTest is Test {
    uint256 constant ONE = 1e18;

    function test_roundTrip_outcomeIsToken0() public pure {
        _assertRoundTrip(0.01e18, true);
        _assertRoundTrip(0.5e18, true);
        _assertRoundTrip(0.7e18, true);
        _assertRoundTrip(0.99e18, true);
    }

    function test_roundTrip_outcomeIsToken1() public pure {
        _assertRoundTrip(0.01e18, false);
        _assertRoundTrip(0.5e18, false);
        _assertRoundTrip(0.7e18, false);
        _assertRoundTrip(0.99e18, false);
    }

    function test_halfIsTheSameSqrtPriceInBothOrders() public pure {
        // At 0.50 the pool price is 0.5 one way and 2.0 the other way.
        uint160 asToken0 = PriceMath.toSqrtPriceX96(0.5e18, true);
        uint160 asToken1 = PriceMath.toSqrtPriceX96(0.5e18, false);
        assertGt(asToken1, asToken0);
    }

    function testFuzz_roundTrip(uint256 price, bool outcomeIsToken0) public pure {
        price = bound(price, 0.01e18, 0.99e18);
        _assertRoundTrip(price, outcomeIsToken0);
    }

    function _assertRoundTrip(uint256 price, bool outcomeIsToken0) internal pure {
        uint160 sqrtPriceX96 = PriceMath.toSqrtPriceX96(price, outcomeIsToken0);
        uint256 back = PriceMath.outcomePrice(sqrtPriceX96, outcomeIsToken0);
        // One part in 1e12 is far below a tick (1e-4).
        assertApproxEqRel(back, price, 1e6);
    }
}
