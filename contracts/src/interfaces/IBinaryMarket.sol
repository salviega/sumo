// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @notice A binary prediction market whose YES and NO tokens can be created
/// and redeemed in pairs against a single collateral. SUMO only needs this
/// surface, so any protocol with split/merge can sit behind it.
interface IBinaryMarket {
    function collateral() external view returns (IERC20);
    function yesToken() external view returns (IERC20);
    function noToken() external view returns (IERC20);
    function resolutionTime() external view returns (uint64);
    function resolved() external view returns (bool);

    /// @notice Pulls `amount` collateral from the caller and mints `amount`
    /// YES and `amount` NO to the caller.
    function split(uint256 amount) external;

    /// @notice Burns `amount` YES and `amount` NO from the caller and returns
    /// `amount` collateral.
    function merge(uint256 amount) external;
}
