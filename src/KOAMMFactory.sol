// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable2Step} from "./base/Ownable2Step.sol";
import {IInsuranceVault} from "./interfaces/IInsuranceVault.sol";

/// @title KOAMMFactory
/// @notice Registers canonical KOAMM pools with deterministic token ordering and bond checks.
contract KOAMMFactory is Ownable2Step {
    error PoolExists();
    error InvalidPool();
    error InvalidTokenList();
    error BondBelowMinimum();

    event PoolRegistered(address indexed pool, address indexed creator, address[] tokens, bytes32 key);
    event CoprocessorsUpdated(address orbitalMath, address tickEngine, address basketSolver);
    event InsuranceVaultUpdated(address insuranceVault);
    event MinBondUpdated(address indexed token, uint256 minBond);

    address public orbitalMath;
    address public tickEngine;
    address public basketSolver;
    IInsuranceVault public insuranceVault;

    mapping(address => uint256) public minBondPerToken;
    mapping(bytes32 => address) public getPool;
    address[] public allPools;

    constructor(
        address owner_,
        address orbitalMath_,
        address tickEngine_,
        address basketSolver_,
        address insuranceVault_
    ) Ownable2Step(owner_) {
        orbitalMath = orbitalMath_;
        tickEngine = tickEngine_;
        basketSolver = basketSolver_;
        insuranceVault = IInsuranceVault(insuranceVault_);
    }

    function allPoolsLength() external view returns (uint256) {
        return allPools.length;
    }

    function setCoprocessors(address orbitalMath_, address tickEngine_, address basketSolver_) external onlyOwner {
        orbitalMath = orbitalMath_;
        tickEngine = tickEngine_;
        basketSolver = basketSolver_;
        emit CoprocessorsUpdated(orbitalMath_, tickEngine_, basketSolver_);
    }

    function setInsuranceVault(address insuranceVault_) external onlyOwner {
        insuranceVault = IInsuranceVault(insuranceVault_);
        emit InsuranceVaultUpdated(insuranceVault_);
    }

    function setMinBond(address token, uint256 minBond) external onlyOwner {
        minBondPerToken[token] = minBond;
        emit MinBondUpdated(token, minBond);
    }

    function registerPool(address pool, address[] memory tokens) external returns (bytes32 key) {
        if (pool == address(0)) revert InvalidPool();
        if (tokens.length < 2 || tokens.length > 8) revert InvalidTokenList();

        address[] memory sorted = _sortedUnique(tokens);
        key = keccak256(abi.encode(sorted));
        if (getPool[key] != address(0)) revert PoolExists();

        for (uint256 i = 0; i < sorted.length; ++i) {
            uint256 minBond = minBondPerToken[sorted[i]];
            if (minBond != 0 && insuranceVault.bondOf(sorted[i]) < minBond) {
                revert BondBelowMinimum();
            }
        }

        getPool[key] = pool;
        allPools.push(pool);

        emit PoolRegistered(pool, msg.sender, sorted, key);
    }

    function computePoolKey(address[] memory tokens) external pure returns (bytes32) {
        address[] memory sorted = _sortedUnique(tokens);
        return keccak256(abi.encode(sorted));
    }

    function _sortedUnique(address[] memory tokens) internal pure returns (address[] memory sorted) {
        sorted = tokens;

        uint256 len = sorted.length;
        for (uint256 i = 1; i < len; ++i) {
            address key = sorted[i];
            uint256 j = i;
            while (j > 0 && sorted[j - 1] > key) {
                sorted[j] = sorted[j - 1];
                --j;
            }
            sorted[j] = key;
        }

        for (uint256 i = 0; i < len; ++i) {
            if (sorted[i] == address(0)) revert InvalidTokenList();
            if (i > 0 && sorted[i] == sorted[i - 1]) revert InvalidTokenList();
        }
    }
}
