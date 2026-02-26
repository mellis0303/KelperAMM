// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IBasketSolver {
    function solveBasketOut(
        uint256 xi,
        uint256[] calldata outReserves,
        uint256[] calldata weights,
        uint256 sumX,
        uint256 sumX2,
        uint256 dNet,
        uint16 n,
        uint256 rInt,
        uint256 kBound,
        uint256 wBound
    ) external pure returns (uint256 t, uint256[] memory outPrime, uint256 sumXPrime, uint256 sumX2Prime);
}
