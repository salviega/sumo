// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";

import {SumoDeploy} from "./SumoDeploy.sol";

/// @notice Unichain Sepolia: SUMO against Uniswap's canonical v4 PoolManager.
/// Unichain is the project's partner integration: the hook and the live demo run here.
contract DeployUnichain is SumoDeploy {
    uint256 internal constant UNICHAIN_SEPOLIA = 1301;
    /// @dev docs.uniswap.org/contracts/v4/deployments, checked on Dec 1, 2026.
    IPoolManager internal constant POOL_MANAGER = IPoolManager(0x00B036B58a818B1BC34d502D3fE730Db729e62AC);

    function run() external {
        require(block.chainid == UNICHAIN_SEPOLIA, "Unichain Sepolia only");
        require(address(POOL_MANAGER).code.length > 0, "PoolManager not deployed");
        vm.startBroadcast();
        deploySumo(POOL_MANAGER);
        vm.stopBroadcast();
    }
}
