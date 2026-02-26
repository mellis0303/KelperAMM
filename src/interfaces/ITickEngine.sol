// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface ITickEngine {
    function detectCrossing(
        uint256 alphaCurrentNorm,
        uint256 kIntMinNorm,
        uint256 kBoundMaxNorm,
        uint256 xi,
        uint256 xj,
        uint256 dNet,
        uint256 rInt,
        uint16 n
    ) external pure returns (bool crosses, uint256 dPartial, uint256 alphaCrossNorm, bool interiorToBoundary);

    function computePartialToCrossing(
        uint256 alphaCurrentNorm,
        uint256 alphaCrossNorm,
        uint256 xi,
        uint256 xj,
        uint256 rInt,
        uint16 n,
        uint256 dMax
    ) external pure returns (uint256 dPartial);

    function boundaryOrthogonalRadius(uint256 rt, uint256 kt, uint16 n) external pure returns (uint256);
}
