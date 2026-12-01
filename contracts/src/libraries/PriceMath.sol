// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {FixedPoint96} from "@uniswap/v4-core/src/libraries/FixedPoint96.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/// @notice Converts between a pool's sqrtPriceX96 and the price of an outcome
/// token in collateral, as an 18-decimal fraction (0.70 = 0.7e18).
/// @dev Outcome tokens and the collateral share the same decimals, so raw
/// pool prices need no decimal adjustment. Which side is the outcome depends
/// on address order, hence the `outcomeIsToken0` flag everywhere.
library PriceMath {
    uint256 internal constant ONE = 1e18;

    /// @return price Collateral per outcome token, 18 decimals.
    function outcomePrice(uint160 sqrtPriceX96, bool outcomeIsToken0) internal pure returns (uint256 price) {
        // token1 per token0, 18 decimals. sqrtP^2 / 2^192, split in two steps
        // so the intermediate value fits in 256 bits.
        uint256 priceX96 = FullMath.mulDiv(sqrtPriceX96, sqrtPriceX96, FixedPoint96.Q96);
        uint256 ratio = FullMath.mulDiv(priceX96, ONE, FixedPoint96.Q96);
        price = outcomeIsToken0 ? ratio : FullMath.mulDiv(ONE, ONE, ratio);
    }

    /// @param price Collateral per outcome token, 18 decimals.
    function toSqrtPriceX96(uint256 price, bool outcomeIsToken0) internal pure returns (uint160) {
        uint256 ratio = outcomeIsToken0 ? price : FullMath.mulDiv(ONE, ONE, price);
        // sqrt(ratio * 2^192 / 1e18)
        uint256 ratioX192 = FullMath.mulDiv(ratio, uint256(FixedPoint96.Q96) << 96, ONE);
        return uint160(Math.sqrt(ratioX192));
    }
}
