// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {HookMiner} from "@uniswap/v4-periphery/src/utils/HookMiner.sol";

import {SumoHook} from "../src/SumoHook.sol";
import {SumoShareDeployer} from "../src/SumoShare.sol";
import {SumoSwapRouter} from "../src/SumoSwapRouter.sol";
import {SumoDemoFactory} from "../src/demo/SumoDemoFactory.sol";
import {DemoArbitrageur} from "../src/demo/DemoArbitrageur.sol";
import {MockUSDC} from "../src/mocks/MockUSDC.sol";

/// @notice Deploys SUMO and the demo contracts against a given PoolManager,
/// and writes their addresses to deployments/<chainId>.json.
abstract contract SumoDeploy is Script {
    /// @dev Forge routes `new X{salt: ...}` through this CREATE2 deployer.
    address internal constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    uint160 internal constant HOOK_FLAGS = uint160(
        Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
            | Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG
    );

    function deploySumo(IPoolManager poolManager) internal {
        MockUSDC usdc = new MockUSDC();
        SumoShareDeployer shareDeployer = new SumoShareDeployer();

        bytes memory constructorArgs = abi.encode(poolManager, shareDeployer);
        (address expected, bytes32 salt) =
            HookMiner.find(CREATE2_DEPLOYER, HOOK_FLAGS, type(SumoHook).creationCode, constructorArgs);
        SumoHook hook = new SumoHook{salt: salt}(poolManager, shareDeployer);
        require(address(hook) == expected, "hook address mismatch");

        SumoSwapRouter router = new SumoSwapRouter(poolManager);
        SumoDemoFactory factory = new SumoDemoFactory(hook, usdc);
        DemoArbitrageur arbitrageur = new DemoArbitrageur(poolManager);

        string memory json = "deployment";
        vm.serializeUint(json, "chainId", block.chainid);
        vm.serializeUint(json, "startBlock", block.number);
        vm.serializeAddress(json, "poolManager", address(poolManager));
        vm.serializeAddress(json, "usdc", address(usdc));
        vm.serializeAddress(json, "hook", address(hook));
        vm.serializeAddress(json, "router", address(router));
        vm.serializeAddress(json, "factory", address(factory));
        json = vm.serializeAddress(json, "arbitrageur", address(arbitrageur));
        vm.writeJson(json, string.concat(vm.projectRoot(), "/deployments/", vm.toString(block.chainid), ".json"));

        console2.log("PoolManager    ", address(poolManager));
        console2.log("MockUSDC       ", address(usdc));
        console2.log("SumoHook       ", address(hook));
        console2.log("SumoSwapRouter ", address(router));
        console2.log("SumoDemoFactory", address(factory));
        console2.log("DemoArbitrageur", address(arbitrageur));
    }
}
