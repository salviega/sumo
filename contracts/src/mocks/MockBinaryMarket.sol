// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {IBinaryMarket} from "../interfaces/IBinaryMarket.sol";
import {OutcomeToken} from "./OutcomeToken.sol";

/// @notice Minimal binary market for the demo: one question, its own YES and
/// NO tokens, split/merge against the collateral, and a resolver that declares
/// the outcome once `resolutionTime` has passed.
contract MockBinaryMarket is IBinaryMarket {
    using SafeERC20 for IERC20;

    error TooEarly();
    error NotResolver();
    error AlreadyResolved();

    event Split(address indexed account, uint256 amount);
    event Merge(address indexed account, uint256 amount);
    event Resolved(bool yesWon);

    IERC20 public immutable collateral;
    OutcomeToken public immutable yes;
    OutcomeToken public immutable no;
    uint64 public immutable resolutionTime;
    address public immutable resolver;
    string public question;

    bool public resolved;
    bool public yesWon;

    constructor(IERC20 collateral_, string memory question_, uint64 resolutionTime_, address resolver_) {
        collateral = collateral_;
        question = question_;
        resolutionTime = resolutionTime_;
        resolver = resolver_;
        yes = new OutcomeToken("SUMO Outcome YES", "YES");
        no = new OutcomeToken("SUMO Outcome NO", "NO");
    }

    function yesToken() external view returns (IERC20) {
        return yes;
    }

    function noToken() external view returns (IERC20) {
        return no;
    }

    function split(uint256 amount) external {
        if (resolved) revert AlreadyResolved();
        collateral.safeTransferFrom(msg.sender, address(this), amount);
        yes.mint(msg.sender, amount);
        no.mint(msg.sender, amount);
        emit Split(msg.sender, amount);
    }

    function merge(uint256 amount) external {
        yes.burn(msg.sender, amount);
        no.burn(msg.sender, amount);
        collateral.safeTransfer(msg.sender, amount);
        emit Merge(msg.sender, amount);
    }

    function resolve(bool yesWon_) external {
        if (msg.sender != resolver) revert NotResolver();
        if (block.timestamp < resolutionTime) revert TooEarly();
        if (resolved) revert AlreadyResolved();
        resolved = true;
        yesWon = yesWon_;
        emit Resolved(yesWon_);
    }
}
