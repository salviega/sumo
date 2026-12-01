// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {FeeCurve} from "../src/libraries/FeeCurve.sol";

contract FeeCurveHarness {
    function fee(FeeCurve.Params memory params, uint64 resolutionTime, uint256 timestamp)
        external
        pure
        returns (uint24)
    {
        return FeeCurve.fee(params, resolutionTime, timestamp);
    }

    function validate(FeeCurve.Params memory params) external pure {
        FeeCurve.validate(params);
    }
}

contract FeeCurveTest is Test {
    FeeCurveHarness harness = new FeeCurveHarness();

    // 0.30% base, 5.00% max, ramp over the last 7 days (fees in pips: 1e6 = 100%).
    FeeCurve.Params params = FeeCurve.Params({baseFee: 3000, maxFee: 50_000, rampStart: 7 days});
    uint64 constant RESOLUTION = 100 days;

    function test_baseFeeBeforeTheRamp() public view {
        assertEq(harness.fee(params, RESOLUTION, 0), 3000);
        assertEq(harness.fee(params, RESOLUTION, RESOLUTION - 7 days), 3000);
    }

    function test_rampIsQuadratic() public view {
        // Halfway through the ramp: base + (max - base) * 0.5^2.
        uint256 halfway = RESOLUTION - 3.5 days;
        assertEq(harness.fee(params, RESOLUTION, halfway), 3000 + (50_000 - 3000) / 4);
    }

    function test_reachesMaxJustBeforeResolution() public view {
        uint24 last = harness.fee(params, RESOLUTION, RESOLUTION - 1);
        assertLe(last, 50_000);
        assertGt(last, 49_990);
    }

    function test_revertsAtResolution() public {
        vm.expectRevert(FeeCurve.MarketClosed.selector);
        harness.fee(params, RESOLUTION, RESOLUTION);
    }

    function test_validate_rejectsBadParams() public {
        vm.expectRevert(FeeCurve.InvalidFeeParams.selector);
        harness.validate(FeeCurve.Params({baseFee: 60_000, maxFee: 50_000, rampStart: 1 days}));

        vm.expectRevert(FeeCurve.InvalidFeeParams.selector);
        harness.validate(FeeCurve.Params({baseFee: 3000, maxFee: 100_001, rampStart: 1 days}));
    }

    function testFuzz_feeStaysWithinBounds(uint256 timestamp) public view {
        timestamp = bound(timestamp, 0, RESOLUTION - 1);
        uint24 fee = harness.fee(params, RESOLUTION, timestamp);
        assertGe(fee, params.baseFee);
        assertLe(fee, params.maxFee);
    }

    function testFuzz_feeNeverDecreasesOverTime(uint256 earlier, uint256 later) public view {
        earlier = bound(earlier, 0, RESOLUTION - 1);
        later = bound(later, earlier, RESOLUTION - 1);
        assertLe(harness.fee(params, RESOLUTION, earlier), harness.fee(params, RESOLUTION, later));
    }
}
