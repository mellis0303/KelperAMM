// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IOrbitalMath} from "../interfaces/IOrbitalMath.sol";
import {WadMath} from "../libraries/WadMath.sol";

/// @title OrbitalMath
/// @notice Stateless pure compute engine for KOAMM invariant math.
contract OrbitalMath is IOrbitalMath {
    using WadMath for uint256;
    using WadMath for int256;

    uint256 public constant MAX_ITER = 8;
    uint256 public constant MIN_RESERVE = 1e6;
    uint256 public constant MIN_W_SQ = 1e6;
    uint256 public constant CONVERGENCE_THRESHOLD = 1e15;
    uint256 public constant DERIVATIVE_EPS = 1e3;
    uint256 public constant MAX_FEE = 5e17;

    error InvalidDimension();
    error InvalidInput();
    error InvariantNotSolved();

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
    ) public pure override returns (uint256 xjPrime, uint256 sumXPrime, uint256 sumX2Prime) {
        if (n < 2) revert InvalidDimension();
        if (xj <= MIN_RESERVE) revert InvalidInput();

        uint256 sqrtN = _sqrtN(n);

        uint256 xiNew = xi + dNet;
        uint256 s0 = sumX + dNet;
        uint256 q0 = sumX2 + dNet * (xiNew + xi);

        uint256 initialPrice = _marginalPriceForGuess(xiNew, xj, rInt);
        uint256 initialOut = dNet.mulWad(initialPrice);
        uint256 maxOut = xj - MIN_RESERVE;
        if (initialOut > maxOut) {
            initialOut = maxOut;
        }
        xjPrime = xj - initialOut;
        if (xjPrime < MIN_RESERVE) xjPrime = MIN_RESERVE;

        bool converged;

        for (uint256 iter = 0; iter < MAX_ITER; ++iter) {
            sumXPrime = s0 - xj + xjPrime;
            sumX2Prime = _updatedQ(q0, xj, xjPrime);

            (int256 fValue, int256 fPrime, uint256 tolerance) =
                _fAndDerivative(sumXPrime, sumX2Prime, xjPrime, n, rInt, kBound, wBound, sqrtN);

            if (fValue.abs() <= tolerance) {
                converged = true;
                break;
            }

            if (fPrime.abs() < DERIVATIVE_EPS) {
                break;
            }

            int256 step = fValue.divWadSigned(fPrime);
            int256 nextX = int256(xjPrime) - step;

            if (nextX < int256(MIN_RESERVE)) {
                xjPrime = MIN_RESERVE;
            } else if (nextX > int256(xj)) {
                xjPrime = xj;
            } else {
                xjPrime = uint256(nextX);
            }
        }

        sumXPrime = s0 - xj + xjPrime;
        sumX2Prime = _updatedQ(q0, xj, xjPrime);
        (int256 postFValue,, uint256 postTolerance) =
            _fAndDerivative(sumXPrime, sumX2Prime, xjPrime, n, rInt, kBound, wBound, sqrtN);
        if (postFValue.abs() > postTolerance || xjPrime == xj) {
            (xjPrime, sumXPrime, sumX2Prime) = _fallbackSolveSwap(
                q0, s0, xj, xjPrime, sumXPrime, sumX2Prime, postFValue, n, rInt, kBound, wBound, sqrtN, initialOut
            );
        }

        (postFValue,, postTolerance) = _fAndDerivative(sumXPrime, sumX2Prime, xjPrime, n, rInt, kBound, wBound, sqrtN);
        if (postFValue.abs() > postTolerance || (dNet != 0 && xjPrime >= xj)) {
            revert InvariantNotSolved();
        }
    }

    function evaluateInvariant(uint256 sumX, uint256 sumX2, uint16 n, uint256 rInt, uint256 kBound, uint256 wBound)
        external
        pure
        override
        returns (int256 fValue, uint256 wNorm)
    {
        if (n < 2) revert InvalidDimension();

        uint256 sqrtN = _sqrtN(n);
        uint256 alpha = sumX.divWad(sqrtN);
        uint256 sSqOverN = (sumX * sumX) / n;
        uint256 wSq = sumX2 > sSqOverN ? sumX2 - sSqOverN : 0;
        wNorm = WadMath.sqrt(wSq);

        int256 a = int256(alpha) - int256(kBound) - int256(rInt.mulWad(sqrtN));
        int256 b = int256(wNorm) - int256(wBound);

        fValue = _squareSigned(a) + _squareSigned(b) - _squareSigned(int256(rInt));
    }

    function marginalPrice(uint256 xi, uint256 xj, uint256 rInt) external pure override returns (uint256 price) {
        if (rInt <= xi || rInt <= xj) revert InvalidInput();
        return (rInt - xi).divWad(rInt - xj);
    }

    function computeFee(
        uint256 sumX,
        uint256 sumX2,
        uint256 sumXPost,
        uint256 sumX2Post,
        uint16 n,
        uint256 f0,
        uint256 f1,
        uint256 f2
    ) public pure override returns (uint256 fee) {
        if (n < 2) revert InvalidDimension();

        uint256 dPre = _dispersion(sumX, sumX2, n);
        uint256 dPost = _dispersion(sumXPost, sumX2Post, n);

        uint256 directional = dPost > dPre ? dPost - dPre : 0;
        uint256 feeRaw = f0 + f1.mulWad(dPre) + f2.mulWad(directional);
        fee = feeRaw > MAX_FEE ? MAX_FEE : feeRaw;
    }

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
    ) external pure override returns (uint256 xjPrime, uint256 sumXPrime, uint256 sumX2Prime, uint256 fee) {
        uint256 dNetEst = dGross.mulWad(WadMath.WAD - f0);
        (, uint256 sxEst, uint256 sx2Est) = solveSwap(xi, xj, sumX, sumX2, dNetEst, n, rInt, kBound, wBound);
        fee = computeFee(sumX, sumX2, sxEst, sx2Est, n, f0, f1, f2);

        uint256 dNet = dGross.mulWad(WadMath.WAD - fee);
        (xjPrime, sumXPrime, sumX2Prime) = solveSwap(xi, xj, sumX, sumX2, dNet, n, rInt, kBound, wBound);
    }

    function _fAndDerivative(
        uint256 sumXPrime,
        uint256 sumX2Prime,
        uint256 xjPrime,
        uint16 n,
        uint256 rInt,
        uint256 kBound,
        uint256 wBound,
        uint256 sqrtN
    ) internal pure returns (int256 fValue, int256 fPrime, uint256 tolerance) {
        uint256 alpha = sumXPrime.divWad(sqrtN);
        uint256 sSqOverN = (sumXPrime * sumXPrime) / n;
        uint256 wSq = sumX2Prime > sSqOverN ? sumX2Prime - sSqOverN : 0;

        uint256 w;
        int256 dBdxj;
        if (wSq < MIN_W_SQ) {
            w = WadMath.sqrt(MIN_W_SQ);
            dBdxj = 0;
        } else {
            w = WadMath.sqrt(wSq);
            uint256 mu = sumXPrime / n;
            dBdxj = (int256(xjPrime) - int256(mu)).divWadSigned(int256(w));
        }

        int256 a = int256(alpha) - int256(kBound) - int256(rInt.mulWad(sqrtN));
        int256 b = int256(w) - int256(wBound);

        fValue = _squareSigned(a) + _squareSigned(b) - _squareSigned(int256(rInt));

        int256 dAdxj = int256(WadMath.WAD).divWadSigned(int256(sqrtN));
        fPrime = 2 * a.mulWadSigned(dAdxj) + 2 * b.mulWadSigned(dBdxj);
        tolerance = _solverTolerance(a, b, rInt);
    }

    function _updatedQ(uint256 q0, uint256 xj, uint256 xjPrime) internal pure returns (uint256) {
        if (xjPrime >= xj) {
            return q0 + (xjPrime - xj) * (xjPrime + xj);
        }
        return q0 - (xj - xjPrime) * (xjPrime + xj);
    }

    function _fallbackSolveSwap(
        uint256 q0,
        uint256 s0,
        uint256 xj,
        uint256 currentXjPrime,
        uint256 currentSumXPrime,
        uint256 currentSumX2Prime,
        int256 currentFValue,
        uint16 n,
        uint256 rInt,
        uint256 kBound,
        uint256 wBound,
        uint256 sqrtN,
        uint256 initialOut
    ) internal pure returns (uint256 bestXjPrime, uint256 bestSumXPrime, uint256 bestSumX2Prime) {
        bestXjPrime = currentXjPrime;
        bestSumXPrime = currentSumXPrime;
        bestSumX2Prime = currentSumX2Prime;
        uint256 bestAbsF = currentFValue.abs();

        uint256 maxOut = xj - MIN_RESERVE;
        if (maxOut == 0) return (bestXjPrime, bestSumXPrime, bestSumX2Prime);

        uint256 probeOut = initialOut == 0 ? maxOut / 16 : initialOut;
        if (probeOut == 0) probeOut = 1;

        uint256 highX = xj;
        (uint256 highS, uint256 highQ) = _candidateState(q0, s0, xj, highX);
        (int256 highF,,) = _fAndDerivative(highS, highQ, highX, n, rInt, kBound, wBound, sqrtN);

        for (uint256 scan = 0; scan < 8; ++scan) {
            if (probeOut > maxOut) probeOut = maxOut;
            uint256 lowX = xj - probeOut;
            (uint256 lowS, uint256 lowQ) = _candidateState(q0, s0, xj, lowX);
            (int256 lowF,,) = _fAndDerivative(lowS, lowQ, lowX, n, rInt, kBound, wBound, sqrtN);
            uint256 lowAbsF = lowF.abs();
            if (lowAbsF < bestAbsF) {
                bestAbsF = lowAbsF;
                bestXjPrime = lowX;
                bestSumXPrime = lowS;
                bestSumX2Prime = lowQ;
            }

            if (_differentSigns(lowF, highF)) {
                return _bisectSwapRoot(q0, s0, xj, lowX, highX, lowF, highF, n, rInt, kBound, wBound, sqrtN);
            }

            if (probeOut == maxOut) break;
            highX = lowX;
            highF = lowF;
            probeOut <<= 1;
        }
    }

    function _bisectSwapRoot(
        uint256 q0,
        uint256 s0,
        uint256 xj,
        uint256 lowX,
        uint256 highX,
        int256 lowF,
        int256 highF,
        uint16 n,
        uint256 rInt,
        uint256 kBound,
        uint256 wBound,
        uint256 sqrtN
    ) internal pure returns (uint256 bestXjPrime, uint256 bestSumXPrime, uint256 bestSumX2Prime) {
        uint256 bestAbsF = type(uint256).max;

        for (uint256 iter = 0; iter < 96; ++iter) {
            uint256 midX = (lowX + highX) >> 1;
            (uint256 midS, uint256 midQ) = _candidateState(q0, s0, xj, midX);
            (int256 midF,, uint256 midTolerance) = _fAndDerivative(midS, midQ, midX, n, rInt, kBound, wBound, sqrtN);
            uint256 midAbsF = midF.abs();
            if (midAbsF < bestAbsF) {
                bestAbsF = midAbsF;
                bestXjPrime = midX;
                bestSumXPrime = midS;
                bestSumX2Prime = midQ;
            }

            if (midAbsF <= midTolerance || lowX + 1 >= highX) {
                break;
            }

            if (_differentSigns(lowF, midF)) {
                highX = midX;
                highF = midF;
            } else {
                lowX = midX;
                lowF = midF;
            }
        }
    }

    function _candidateState(uint256 q0, uint256 s0, uint256 xj, uint256 xjPrime)
        internal
        pure
        returns (uint256 sumXPrime, uint256 sumX2Prime)
    {
        sumXPrime = s0 - xj + xjPrime;
        sumX2Prime = _updatedQ(q0, xj, xjPrime);
    }

    function _differentSigns(int256 a, int256 b) internal pure returns (bool) {
        return (a < 0 && b > 0) || (a > 0 && b < 0);
    }

    function _sqrtN(uint16 n) internal pure returns (uint256) {
        return WadMath.sqrt(uint256(n) * WadMath.WAD * WadMath.WAD);
    }

    function _dispersion(uint256 sumX, uint256 sumX2, uint16 n) internal pure returns (uint256) {
        uint256 sSqOverN = (sumX * sumX) / n;
        uint256 wSq = sumX2 > sSqOverN ? sumX2 - sSqOverN : 0;
        uint256 w = WadMath.sqrt(wSq);
        return w.divWad(sumX + WadMath.WAD);
    }

    function _marginalPriceForGuess(uint256 xiNew, uint256 xj, uint256 rInt) internal pure returns (uint256) {
        if (rInt <= xiNew || rInt <= xj) {
            return WadMath.WAD;
        }
        return (rInt - xiNew).divWad(rInt - xj);
    }

    function _squareSigned(int256 x) internal pure returns (int256) {
        uint256 ux = x.abs();
        uint256 sq = ux * ux;
        if (sq > uint256(type(int256).max)) revert InvalidInput();
        return int256(sq);
    }

    function _solverTolerance(int256 a, int256 b, uint256 rInt) internal pure returns (uint256 tolerance) {
        tolerance = 2 * (a.abs() + b.abs() + rInt) + 1;
        if (tolerance < CONVERGENCE_THRESHOLD) {
            tolerance = CONVERGENCE_THRESHOLD;
        }
    }
}
