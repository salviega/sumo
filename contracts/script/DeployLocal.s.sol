// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {V4PoolManagerDeployer} from "hookmate/artifacts/V4PoolManager.sol";

import {SumoDeploy} from "./SumoDeploy.sol";

/// @notice Local Anvil: deploys a v4 PoolManager first, then SUMO.
contract DeployLocal is SumoDeploy {
    function run() external {
        require(block.chainid == 31337, "local Anvil only");
        vm.startBroadcast();
        IPoolManager poolManager = IPoolManager(V4PoolManagerDeployer.deploy(msg.sender));
        deploySumo(poolManager);
        vm.stopBroadcast();
    }
}
