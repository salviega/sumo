// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @notice Time-based LP fee: flat at `baseFee` until `rampStart` before
/// resolution, then rising quadratically to `maxFee` (spec 05 §6). Fees are
/// in pips, as Uniswap v4 expects (1_000_000 = 100%).
library FeeCurve {
    error MarketClosed();
    error InvalidFeeParams();

    /// @dev Hard cap on any SUMO fee: 10%.
    uint24 internal constant MAX_FEE_CAP = 100_000;
    uint256 private constant ONE = 1e18;

    struct Params {
        uint24 baseFee;
        uint24 maxFee;
        uint32 rampStart;
    }

    function validate(Params memory params) internal pure {
        if (params.baseFee > params.maxFee || params.maxFee > MAX_FEE_CAP) revert InvalidFeeParams();
    }

    function fee(Params memory params, uint64 resolutionTime, uint256 timestamp) internal pure returns (uint24) {
        if (timestamp >= resolutionTime) revert MarketClosed();
        uint256 remaining = resolutionTime - timestamp;
        if (remaining >= params.rampStart) return params.baseFee;

        // progress goes from 0 (ramp starts) to 1 (resolution), 18 decimals.
        uint256 progress = ONE - remaining * ONE / params.rampStart;
        uint256 extra = uint256(params.maxFee - params.baseFee) * progress / ONE * progress / ONE;
        return params.baseFee + uint24(extra);
    }
}
