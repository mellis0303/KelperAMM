// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ITickEngine} from "../interfaces/ITickEngine.sol";
import {WadMath} from "../libraries/WadMath.sol";

/// @title TickEngine
/// @notice Stateless tick crossing and segmentation helpers for KOAMM v2.
contract TickEngine is ITickEngine {
    using WadMath for uint256;

    uint256 public constant WAD = 1e18;

    error InvalidDimension();

    function detectCrossing(
        uint256 alphaCurrentNorm,
        uint256 kIntMinNorm,
        uint256 kBoundMaxNorm,
        uint256 xi,
        uint256 xj,
        uint256 dNet,
        uint256 rInt,
        uint16 n
    )
        external
        pure
        override
        returns (bool crosses, uint256 dPartial, uint256 alphaCrossNorm, bool interiorToBoundary)
    {
        if (n < 2) revert InvalidDimension();

        uint256 priceEst = _priceEstimate(xi, xj, dNet, rInt);
        uint256 amountOutEst = dNet.mulWad(priceEst);

        uint256 sDelta = dNet > amountOutEst ? dNet - amountOutEst : 0;
        uint256 invSqrtN = WAD.divWad(_sqrtN(n));
        uint256 alphaPostEst = alphaCurrentNorm + sDelta.mulWad(invSqrtN);

        if (alphaPostEst < kBoundMaxNorm) {
            crosses = true;
            alphaCrossNorm = kBoundMaxNorm;
            interiorToBoundary = false;
            dPartial = computePartialToCrossing(alphaCurrentNorm, alphaCrossNorm, xi, xj, rInt, n, dNet);
            return (crosses, dPartial, alphaCrossNorm, interiorToBoundary);
        }

        if (alphaPostEst > kIntMinNorm) {
            crosses = true;
            alphaCrossNorm = kIntMinNorm;
            interiorToBoundary = true;
            dPartial = computePartialToCrossing(alphaCurrentNorm, alphaCrossNorm, xi, xj, rInt, n, dNet);
            return (crosses, dPartial, alphaCrossNorm, interiorToBoundary);
        }

        return (false, 0, 0, false);
    }

    function computePartialToCrossing(
        uint256 alphaCurrentNorm,
        uint256 alphaCrossNorm,
        uint256 xi,
        uint256 xj,
        uint256 rInt,
        uint16 n,
        uint256 dMax
    ) public pure override returns (uint256 dPartial) {
        if (n < 2) revert InvalidDimension();

        uint256 deltaAlpha =
            alphaCrossNorm > alphaCurrentNorm ? alphaCrossNorm - alphaCurrentNorm : alphaCurrentNorm - alphaCrossNorm;

        uint256 sqrtN = _sqrtN(n);
        uint256 p = _priceEstimate(xi, xj, 0, rInt);

        int256 denomSigned = int256(WAD) - int256(p);
        uint256 denomAbs = WadMath.abs(denomSigned);
        if (denomAbs == 0) return dMax;

        uint256 numerator = deltaAlpha.mulWad(sqrtN);
        dPartial = numerator.divWad(denomAbs);
        if (dPartial > dMax) dPartial = dMax;
    }

    function boundaryOrthogonalRadius(uint256 rt, uint256 kt, uint16 n) external pure override returns (uint256) {
        if (n < 2) revert InvalidDimension();

        uint256 sqrtN = _sqrtN(n);
        uint256 center = rt.mulWad(sqrtN);
        uint256 delta = kt > center ? kt - center : center - kt;

        uint256 rtSq = rt * rt;
        uint256 deltaSq = delta * delta;

        if (rtSq <= deltaSq) {
            return 0;
        }
        return WadMath.sqrt(rtSq - deltaSq);
    }

    function _priceEstimate(uint256 xi, uint256 xj, uint256 dNet, uint256 rInt) internal pure returns (uint256) {
        if (rInt <= xi + dNet || rInt <= xj) {
            return WAD;
        }
        return (rInt - xi - dNet).divWad(rInt - xj);
    }

    function _sqrtN(uint16 n) internal pure returns (uint256) {
        return WadMath.sqrt(uint256(n) * WAD * WAD);
    }
}
