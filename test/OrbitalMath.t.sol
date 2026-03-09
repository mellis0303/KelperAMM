// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {OrbitalMath} from "../src/coprocessors/OrbitalMath.sol";

contract OrbitalMathTest is Test {
    OrbitalMath internal math;

    function setUp() external {
        math = new OrbitalMath();
    }

    function testSolveSwapNearEquilibriumWithRegularization() external view {
        uint256 xi = 1_000_000e18;
        uint256 xj = 1_000_000e18;
        uint16 n = 3;
        uint256 sumX = 3_000_000e18;
        uint256 sumX2 = 3 * (1_000_000e18 * 1_000_000e18);

        uint256 discriminant = (sumX * sumX) - (uint256(n - 1) * sumX2);
        uint256 rInt = (sumX + _sqrt(discriminant)) / (n - 1);

        (uint256 xjPrime, uint256 sxPrime, uint256 sx2Prime) =
            math.solveSwap(xi, xj, sumX, sumX2, 100e18, n, rInt, 0, 0);

        assertLt(xjPrime, xj);
        assertGt(xjPrime, 0);
        assertGt(sxPrime, 0);
        assertGt(sx2Prime, 0);
    }

    function testComputeFeeDirectionalPenalty() external view {
        uint16 n = 3;
        uint256 sumX = 3_000_000e18;
        uint256 sumX2 = 3 * (1_000_000e18 * 1_000_000e18);

        uint256 sumXPost = sumX;
        uint256 sumX2Post = sumX2 + 50_000e36;

        uint256 fee = math.computeFee(sumX, sumX2, sumXPost, sumX2Post, n, 3e15, 5e16, 2e17);
        assertGt(fee, 3e15);
        assertLe(fee, 5e17);
    }

    function _sqrt(uint256 x) internal pure returns (uint256) {
        if (x == 0) return 0;
        uint256 z = (x + 1) / 2;
        uint256 y = x;
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
        return y;
    }
}
