// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IOrbitalMath {
    function solveSwap(
        uint256 xi,
        uint256 xj,
        uint256 sumX,
        uint256 sumX2,
        uint256 dNet,
        uint16 n,
        uint256 rInt,
        uint256 kBound,
        uint256 wBound
    ) external pure returns (uint256 xjPrime, uint256 sumXPrime, uint256 sumX2Prime);

    function evaluateInvariant(uint256 sumX, uint256 sumX2, uint16 n, uint256 rInt, uint256 kBound, uint256 wBound)
        external
        pure
        returns (int256 fValue, uint256 wNorm);

    function marginalPrice(uint256 xi, uint256 xj, uint256 rInt) external pure returns (uint256 price);

    function computeFee(
        uint256 sumX,
        uint256 sumX2,
        uint256 sumXPost,
        uint256 sumX2Post,
        uint16 n,
        uint256 f0,
        uint256 f1,
        uint256 f2
    ) external pure returns (uint256 fee);

    function solveSwapWithFee(
        uint256 xi,
        uint256 xj,
        uint256 sumX,
        uint256 sumX2,
        uint256 dGross,
        uint16 n,
        uint256 rInt,
        uint256 kBound,
        uint256 wBound,
        uint256 f0,
        uint256 f1,
        uint256 f2
    ) external pure returns (uint256 xjPrime, uint256 sumXPrime, uint256 sumX2Prime, uint256 fee);
}
