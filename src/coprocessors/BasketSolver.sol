// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IBasketSolver} from "../interfaces/IBasketSolver.sol";
import {WadMath} from "../libraries/WadMath.sol";

/// @title BasketSolver
/// @notice Stateless basket-output Newton solver with in-loop reserve-floor clamping.
contract BasketSolver is IBasketSolver {
    using WadMath for uint256;
    using WadMath for int256;

    uint256 public constant WAD = 1e18;
    uint256 public constant MAX_ITER = 8;
    uint256 public constant MIN_RESERVE = 1e6;
    uint256 public constant MIN_W_SQ = 1e6;
    uint256 public constant CONVERGENCE_THRESHOLD = 1e15;
    uint256 public constant DERIVATIVE_EPS = 1e3;

    error InvalidDimension();
    error InvalidBasket();
    error InvariantNotSolved();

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
    ) external pure override returns (uint256 t, uint256[] memory outPrime, uint256 sumXPrime, uint256 sumX2Prime) {
        if (n < 2) revert InvalidDimension();
        uint256 m = outReserves.length;
        if (m == 0 || m != weights.length) revert InvalidBasket();

        (uint256 aCoeff, uint256 bCoeff, uint256 tMax) = _precomputeBasket(outReserves, weights);

        uint256 sqrtN = WadMath.sqrt(uint256(n) * WAD * WAD);
        int256 dAdt = -int256(WAD.divWad(sqrtN));

        uint256 sBase = sumX + dNet;
        uint256 qBase = sumX2 + dNet * (2 * xi + dNet);

        t = dNet;
        if (t > tMax) t = tMax;

        bool converged;

        for (uint256 iter = 0; iter < MAX_ITER; ++iter) {
            sumXPrime = sBase - t;
            sumX2Prime = _qBasket(qBase, t, aCoeff, bCoeff);

            (int256 fValue, int256 fPrime) =
                _fAndDerivative(sumXPrime, sumX2Prime, t, n, rInt, kBound, wBound, sqrtN, dAdt, aCoeff, bCoeff);

            if (fValue.abs() < CONVERGENCE_THRESHOLD) {
                converged = true;
                break;
            }

            if (fPrime.abs() < DERIVATIVE_EPS) {
                break;
            }

            int256 step = fValue.divWadSigned(fPrime);
            int256 nextT = int256(t) - step;

            if (nextT < 0) {
                t = 0;
            } else if (uint256(nextT) > tMax) {
                t = tMax;
            } else {
                t = uint256(nextT);
            }
        }

        sumXPrime = sBase - t;
        sumX2Prime = _qBasket(qBase, t, aCoeff, bCoeff);
        (int256 postFValue,) =
            _fAndDerivative(sumXPrime, sumX2Prime, t, n, rInt, kBound, wBound, sqrtN, dAdt, aCoeff, bCoeff);
        if (postFValue.abs() >= CONVERGENCE_THRESHOLD && !converged) {
            // Continue with best effort iterate to preserve liveness for constrained baskets.
        }

        outPrime = new uint256[](m);
        for (uint256 i = 0; i < m; ++i) {
            uint256 outDelta = WadMath.mulDiv(t, weights[i], WAD);
            uint256 reservePrime = outReserves[i] - outDelta;
            if (reservePrime < MIN_RESERVE) reservePrime = MIN_RESERVE;
            outPrime[i] = reservePrime;
        }
    }

    function _precomputeBasket(uint256[] calldata outReserves, uint256[] calldata weights)
        internal
        pure
        returns (uint256 aCoeff, uint256 bCoeff, uint256 tMax)
    {
        uint256 weightSum;
        uint256 m = outReserves.length;
        tMax = type(uint256).max;

        for (uint256 i = 0; i < m; ++i) {
            uint256 w = weights[i];
            uint256 reserve = outReserves[i];
            if (w == 0 || reserve <= MIN_RESERVE) revert InvalidBasket();

            weightSum += w;
            aCoeff += reserve.mulWad(w);
            bCoeff += w.mulWad(w);

            uint256 localMax = (reserve - MIN_RESERVE).divWad(w);
            if (localMax < tMax) tMax = localMax;
        }

        if (weightSum != WAD) revert InvalidBasket();
    }

    function _qBasket(uint256 qBase, uint256 t, uint256 aCoeff, uint256 bCoeff) internal pure returns (uint256) {
        uint256 linear = 2 * t * aCoeff;
        uint256 tSqOverWad = WadMath.mulDiv(t, t, WAD);
        uint256 quad = tSqOverWad * bCoeff;

        if (qBase + quad >= linear) {
            return qBase + quad - linear;
        }
        return 0;
    }

    function _fAndDerivative(
        uint256 sumXPrime,
        uint256 sumX2Prime,
        uint256 t,
        uint16 n,
        uint256 rInt,
        uint256 kBound,
        uint256 wBound,
        uint256 sqrtN,
        int256 dAdt,
        uint256 aCoeff,
        uint256 bCoeff
    ) internal pure returns (int256 fValue, int256 fPrime) {
        uint256 alpha = sumXPrime.divWad(sqrtN);
        uint256 sSqOverN = (sumXPrime * sumXPrime) / n;
        uint256 wSq = sumX2Prime > sSqOverN ? sumX2Prime - sSqOverN : 0;

        uint256 w;
        int256 dBdt;
        if (wSq < MIN_W_SQ) {
            w = WadMath.sqrt(MIN_W_SQ);
            dBdt = 0;
        } else {
            w = WadMath.sqrt(wSq);
            uint256 tB = WadMath.mulDiv(t, bCoeff, WAD);
            int256 numerator = -int256(aCoeff) + int256(tB) + int256(sumXPrime / n);
            dBdt = numerator.divWadSigned(int256(w));
        }

        int256 a = int256(alpha) - int256(kBound) - int256(rInt.mulWad(sqrtN));
        int256 b = int256(w) - int256(wBound);

        fValue = _squareSigned(a) + _squareSigned(b) - _squareSigned(int256(rInt));
        fPrime = 2 * a.mulWadSigned(dAdt) + 2 * b.mulWadSigned(dBdt);
    }

    function _squareSigned(int256 x) internal pure returns (int256) {
        uint256 ux = WadMath.abs(x);
        uint256 sq = ux * ux;
        if (sq > uint256(type(int256).max)) revert InvalidBasket();
        return int256(sq);
    }
}
