// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IInsuranceVault} from "./interfaces/IInsuranceVault.sol";
import {IERC20Minimal} from "./interfaces/IERC20Minimal.sol";
import {Ownable2Step} from "./base/Ownable2Step.sol";
import {SafeTransferLib} from "./libraries/SafeTransferLib.sol";

/// @title InsuranceVault
/// @notice Holds listing bonds and executes slashing for KOAMM pools.
contract InsuranceVault is IInsuranceVault, Ownable2Step {
    using SafeTransferLib for IERC20Minimal;

    error NotSlasher();
    error InvalidAmount();

    mapping(address => uint256) public override bondOf;
    mapping(address => bool) public isSlasher;

    event SlasherUpdated(address indexed slasher, bool allowed);
    event BondWithdrawn(address indexed token, address indexed recipient, uint256 amount);

    constructor(address owner_) Ownable2Step(owner_) {}

    modifier onlySlasher() {
        if (!(msg.sender == owner || isSlasher[msg.sender])) revert NotSlasher();
        _;
    }

    function setSlasher(address slasher, bool allowed) external onlyOwner {
        isSlasher[slasher] = allowed;
        emit SlasherUpdated(slasher, allowed);
    }

    function depositInsuranceBond(address token, uint256 amount) external override {
        if (amount == 0) revert InvalidAmount();

        IERC20Minimal(token).safeTransferFrom(msg.sender, address(this), amount);
        bondOf[token] += amount;

        emit BondDeposited(token, msg.sender, amount);
    }

    function slashBond(address token, uint256 lossAmount, address recipient, bool injectToPool)
        external
        override
        onlySlasher
    {
        if (lossAmount == 0) revert InvalidAmount();

        uint256 available = bondOf[token];
        uint256 slashAmount = lossAmount > available ? available : lossAmount;
        bondOf[token] = available - slashAmount;

        IERC20Minimal(token).safeTransfer(recipient, slashAmount);
        emit BondSlashed(token, recipient, slashAmount, injectToPool);
    }

    function withdrawBond(address token, uint256 amount, address recipient) external onlyOwner {
        if (amount == 0) revert InvalidAmount();
        uint256 available = bondOf[token];
        if (amount > available) amount = available;

        bondOf[token] = available - amount;
        IERC20Minimal(token).safeTransfer(recipient, amount);
        emit BondWithdrawn(token, recipient, amount);
    }
}
