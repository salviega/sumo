// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId} from "@uniswap/v4-core/src/types/PoolId.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {SqrtPriceMath} from "@uniswap/v4-core/src/libraries/SqrtPriceMath.sol";
import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {FixedPoint128} from "@uniswap/v4-core/src/libraries/FixedPoint128.sol";

/// @notice Tokens behind a full-range position, uncollected fees included.
/// The SUMO pair and the plain pair are valued with the same code.
library PositionMath {
    using StateLibrary for IPoolManager;

    function fullRangeAmounts(IPoolManager poolManager, PoolKey memory key, address owner, uint128 liquidity)
        internal
        view
        returns (uint256 amount0, uint256 amount1)
    {
        if (liquidity == 0) return (0, 0);
        PoolId id = key.toId();
        int24 tickLower = TickMath.minUsableTick(key.tickSpacing);
        int24 tickUpper = TickMath.maxUsableTick(key.tickSpacing);
        (amount0, amount1) = _principal(poolManager, id, tickLower, tickUpper, liquidity);
        (uint256 fees0, uint256 fees1) = _fees(poolManager, id, owner, tickLower, tickUpper, liquidity);
        amount0 += fees0;
        amount1 += fees1;
    }

    function _principal(IPoolManager poolManager, PoolId id, int24 tickLower, int24 tickUpper, uint128 liquidity)
        private
        view
        returns (uint256 amount0, uint256 amount1)
    {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(id);
        amount0 = SqrtPriceMath.getAmount0Delta(sqrtPriceX96, TickMath.getSqrtPriceAtTick(tickUpper), liquidity, false);
        amount1 = SqrtPriceMath.getAmount1Delta(TickMath.getSqrtPriceAtTick(tickLower), sqrtPriceX96, liquidity, false);
    }

    function _fees(
        IPoolManager poolManager,
        PoolId id,
        address owner,
        int24 tickLower,
        int24 tickUpper,
        uint128 liquidity
    ) private view returns (uint256 fees0, uint256 fees1) {
        (, uint256 last0, uint256 last1) = poolManager.getPositionInfo(id, owner, tickLower, tickUpper, bytes32(0));
        (uint256 inside0, uint256 inside1) = poolManager.getFeeGrowthInside(id, tickLower, tickUpper);
        unchecked {
            fees0 = FullMath.mulDiv(inside0 - last0, liquidity, FixedPoint128.Q128);
            fees1 = FullMath.mulDiv(inside1 - last1, liquidity, FixedPoint128.Q128);
        }
    }
}
