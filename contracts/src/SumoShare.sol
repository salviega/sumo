// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice LP shares of one SUMO pair. One token per market; only the hook
/// that deployed it mints and burns. 6 decimals, like the collateral.
contract SumoShare is ERC20 {
    error OnlyHook();

    address public immutable hook;

    constructor(address hook_) ERC20("SUMO LP share", "SUMO-LP") {
        hook = hook_;
    }

    modifier onlyHook() {
        if (msg.sender != hook) revert OnlyHook();
        _;
    }

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external onlyHook {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external onlyHook {
        _burn(from, amount);
    }
}

/// @notice Deploys share tokens for the hook. Kept out of SumoHook so the
/// hook's bytecode stays under the 24 KB contract size limit.
contract SumoShareDeployer {
    /// @return shares A token whose minter is the caller.
    function deploy() external returns (SumoShare shares) {
        shares = new SumoShare(msg.sender);
    }
}
