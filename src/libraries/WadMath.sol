// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title WadMath
/// @notice Fixed-point helpers used across KOAMM contracts.
library WadMath {
    uint256 internal constant WAD = 1e18;

    error DivisionByZero();
    error MulDivOverflow();
    error InvalidWadInput();

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    function abs(int256 x) internal pure returns (uint256) {
        return uint256(x >= 0 ? x : -x);
    }

    function clamp(uint256 x, uint256 low, uint256 high) internal pure returns (uint256) {
        if (x < low) return low;
        if (x > high) return high;
        return x;
    }

    function mulWad(uint256 a, uint256 b) internal pure returns (uint256) {
        return mulDiv(a, b, WAD);
    }

    function divWad(uint256 a, uint256 b) internal pure returns (uint256) {
        return mulDiv(a, WAD, b);
    }

    function mulWadSigned(int256 a, int256 b) internal pure returns (int256) {
        bool negative = (a < 0) != (b < 0);
        uint256 ua = abs(a);
        uint256 ub = abs(b);
        uint256 unsignedResult = mulDiv(ua, ub, WAD);
        if (negative) {
            return -int256(unsignedResult);
        }
        return int256(unsignedResult);
    }

    function divWadSigned(int256 a, int256 b) internal pure returns (int256) {
        if (b == 0) revert DivisionByZero();
        bool negative = (a < 0) != (b < 0);
        uint256 ua = abs(a);
        uint256 ub = abs(b);
        uint256 unsignedResult = mulDiv(ua, WAD, ub);
        if (negative) {
            return -int256(unsignedResult);
        }
        return int256(unsignedResult);
    }

    /// @dev Full precision floor(a * b / denominator).
    function mulDiv(uint256 a, uint256 b, uint256 denominator) internal pure returns (uint256 result) {
        if (denominator == 0) revert DivisionByZero();
        unchecked {
            uint256 prod0;
            uint256 prod1;
            assembly {
                let mm := mulmod(a, b, not(0))
                prod0 := mul(a, b)
                prod1 := sub(sub(mm, prod0), lt(mm, prod0))
            }

            if (prod1 == 0) {
                return prod0 / denominator;
            }

            if (denominator <= prod1) revert MulDivOverflow();

            uint256 remainder;
            assembly {
                remainder := mulmod(a, b, denominator)
                prod1 := sub(prod1, gt(remainder, prod0))
                prod0 := sub(prod0, remainder)
            }

            uint256 twos = denominator & (~denominator + 1);
            assembly {
                denominator := div(denominator, twos)
                prod0 := div(prod0, twos)
                twos := add(div(sub(0, twos), twos), 1)
            }

            prod0 |= prod1 * twos;

            uint256 inv = (3 * denominator) ^ 2;
            inv *= 2 - denominator * inv;
            inv *= 2 - denominator * inv;
            inv *= 2 - denominator * inv;
            inv *= 2 - denominator * inv;
            inv *= 2 - denominator * inv;
            inv *= 2 - denominator * inv;

            result = prod0 * inv;
            return result;
        }
    }

    /// @dev Integer sqrt, rounded down.
    function sqrt(uint256 x) internal pure returns (uint256) {
        if (x == 0) return 0;
        uint256 z = (x + 1) / 2;
        uint256 y = x;
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
        return y;
    }

    /// @notice log2(x) where x is WAD-scaled and output is WAD-scaled signed value.
    function log2Wad(uint256 x) internal pure returns (int256) {
        if (x == 0) revert InvalidWadInput();

        int256 result = 0;

        while (x < WAD) {
            x <<= 1;
            result -= int256(WAD);
        }

        while (x >= 2 * WAD) {
            x >>= 1;
            result += int256(WAD);
        }

        // Fractional bits by iterative squaring.
        for (uint8 i = 0; i < 64; ++i) {
            x = mulDiv(x, x, WAD);
            if (x >= 2 * WAD) {
                x >>= 1;
                result += int256(WAD >> (i + 1));
            }
        }

        return result;
    }

    function absLog2DeviationFromOne(uint256 ratioWad) internal pure returns (uint256) {
        int256 v = log2Wad(ratioWad);
        return abs(v);
    }

    function toWad(uint256 amount, uint8 decimals_) internal pure returns (uint256) {
        if (decimals_ == 18) return amount;
        if (decimals_ < 18) return amount * (10 ** (18 - decimals_));
        return amount / (10 ** (decimals_ - 18));
    }

    function fromWad(uint256 wadAmount, uint8 decimals_) internal pure returns (uint256) {
        if (decimals_ == 18) return wadAmount;
        if (decimals_ < 18) return wadAmount / (10 ** (18 - decimals_));
        return wadAmount * (10 ** (decimals_ - 18));
    }
}
