// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {CurrencySettler} from "@openzeppelin/uniswap-hooks/src/utils/CurrencySettler.sol";

import {IPoolManager, SwapParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";

/// @notice Minimal exact-input swap router. Works the same on a SUMO pair and
/// on a plain pair, so the demo bots send identical calls to both.
contract SumoSwapRouter is IUnlockCallback {
    using CurrencySettler for Currency;

    error OnlyPoolManager();
    error InsufficientOutput(uint256 amountOut, uint256 minAmountOut);

    IPoolManager public immutable poolManager;

    struct SwapData {
        address payer;
        PoolKey key;
        bool zeroForOne;
        uint256 amountIn;
        uint256 minAmountOut;
        uint160 sqrtPriceLimitX96;
    }

    constructor(IPoolManager poolManager_) {
        poolManager = poolManager_;
    }

    /// @notice Swaps up to `amountIn` of the input token. With a price limit,
    /// the swap stops at that price and only the needed input is taken.
    /// @param sqrtPriceLimitX96 0 for no limit.
    /// @return amountOut Output tokens sent to the caller.
    function swapExactIn(
        PoolKey calldata key,
        bool zeroForOne,
        uint256 amountIn,
        uint256 minAmountOut,
        uint160 sqrtPriceLimitX96
    ) external returns (uint256 amountOut) {
        bytes memory result = poolManager.unlock(
            abi.encode(SwapData(msg.sender, key, zeroForOne, amountIn, minAmountOut, sqrtPriceLimitX96))
        );
        amountOut = abi.decode(result, (uint256));
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();
        SwapData memory swap = abi.decode(data, (SwapData));

        uint160 limit = swap.sqrtPriceLimitX96;
        if (limit == 0) limit = swap.zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1;

        BalanceDelta delta = poolManager.swap(
            swap.key,
            SwapParams({zeroForOne: swap.zeroForOne, amountSpecified: -int256(swap.amountIn), sqrtPriceLimitX96: limit}),
            ""
        );

        (Currency input, Currency output) =
            swap.zeroForOne ? (swap.key.currency0, swap.key.currency1) : (swap.key.currency1, swap.key.currency0);
        (int128 inputDelta, int128 outputDelta) =
            swap.zeroForOne ? (delta.amount0(), delta.amount1()) : (delta.amount1(), delta.amount0());

        uint256 amountOut = uint256(uint128(outputDelta));
        if (amountOut < swap.minAmountOut) revert InsufficientOutput(amountOut, swap.minAmountOut);

        input.settle(poolManager, swap.payer, uint256(uint128(-inputDelta)), false);
        output.take(poolManager, swap.payer, amountOut, false);
        return abi.encode(amountOut);
    }
}
