// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title BinMath
/// @notice Bin-based price calculations using 128.128 fixed-point arithmetic.
/// @dev price(binId) = (1 + binStep/10_000) ^ (binId - OFFSET)
///      Uses uint256 where upper 128 bits = integer part, lower 128 bits = fractional part.
///      SCALE = 1 << 128 represents 1.0 in this encoding.
library BinMath {
    /// @notice The bin ID offset. binId == OFFSET corresponds to price = 1.0
    uint24 constant OFFSET = 8_388_608; // 2^23

    /// @notice 128.128 fixed-point representation of 1.0
    uint256 constant SCALE = 1 << 128;

    /// @notice Maximum number of bins that can be crossed in a single swap
    uint24 constant MAX_BIN_CROSS = 500;

    /// @notice Calculate the 128.128 fixed-point price for a given bin ID and bin step.
    /// @param binId The bin ID
    /// @param binStep The bin step in basis points (1-200)
    /// @return price The price in 128.128 fixed-point format
    function getPriceFromId(uint24 binId, uint16 binStep) internal pure returns (uint256 price) {
        require(binStep >= 1 && binStep <= 200, "BinMath: INVALID_BIN_STEP");

        uint256 base = getBase(binStep);

        if (binId >= OFFSET) {
            // Positive exponent: price = base ^ (binId - OFFSET)
            uint256 exp = uint256(binId - OFFSET);
            price = power(base, exp);
        } else {
            // Negative exponent: price = 1 / base ^ (OFFSET - binId)
            // In fixed-point: price = SCALE^2 / power(base, OFFSET - binId)
            uint256 exp = uint256(OFFSET - binId);
            uint256 basePow = power(base, exp);
            require(basePow > 0, "BinMath: ZERO_POWER");
            // SCALE * SCALE / basePow = (1.0 / basePow) in 128.128
            price = mulDiv(SCALE, SCALE, basePow);
        }
    }

    /// @notice Get the bin ID closest to a given 128.128 fixed-point price.
    /// @param price The price in 128.128 fixed-point format
    /// @param binStep The bin step in basis points (1-200)
    /// @return binId The closest bin ID
    function getIdFromPrice(uint256 price, uint16 binStep) internal pure returns (uint24 binId) {
        require(price > 0, "BinMath: ZERO_PRICE");
        require(binStep >= 1 && binStep <= 200, "BinMath: INVALID_BIN_STEP");

        uint256 base = getBase(binStep);

        // Binary search for the exponent.
        // If price >= SCALE (1.0), the exponent is positive (binId >= OFFSET).
        // If price < SCALE (1.0), the exponent is negative (binId < OFFSET).

        if (price >= SCALE) {
            // Find exp such that base^exp <= price < base^(exp+1)
            uint256 exp = _findExponent(base, price);
            uint256 candidate = OFFSET + exp;
            require(candidate <= type(uint24).max, "BinMath: BIN_ID_OVERFLOW");
            binId = uint24(candidate);
        } else {
            // price < 1.0; find exp such that base^exp > 1/price
            // Equivalent: find exp such that SCALE^2/base^exp <= price
            // Invert: work with invPrice = SCALE^2 / price, then find exp for invPrice
            uint256 invPrice = mulDiv(SCALE, SCALE, price);
            uint256 exp = _findExponent(base, invPrice);
            // The bin ID is OFFSET - exp. But we need to check rounding.
            // If base^exp == invPrice exactly, then price = 1/base^exp exactly.
            // Otherwise, the bin below is correct.
            uint256 powVal = power(base, exp);
            if (powVal < invPrice) {
                // base^exp < invPrice means actual price is between bin (OFFSET-exp) and (OFFSET-exp-1)
                // We pick the bin whose price is <= given price, i.e. OFFSET - exp - 1...
                // Actually, we need the closest bin.
                // price is between 1/base^(exp+1) and 1/base^exp
                // The bin at OFFSET-exp has price = 1/base^exp >= price
                // The bin at OFFSET-exp-1 has price = 1/base^(exp+1) <= price
                // For a floor-like behavior (bin whose price <= given price), use OFFSET - exp - 1
                // But for "closest bin", we can check midpoint. Let's go floor for consistency.
                require(OFFSET >= exp + 1, "BinMath: BIN_ID_UNDERFLOW");
                binId = uint24(OFFSET - exp - 1);
            } else {
                require(OFFSET >= exp, "BinMath: BIN_ID_UNDERFLOW");
                binId = uint24(OFFSET - exp);
            }
        }
    }

    /// @notice Compute the 128.128 fixed-point base for a given binStep.
    /// @dev base = 1 + binStep / 10_000, encoded as SCALE + (binStep * SCALE) / 10_000
    /// @param binStep The bin step in basis points
    /// @return base The base in 128.128 fixed-point
    function getBase(uint16 binStep) internal pure returns (uint256 base) {
        base = SCALE + (uint256(binStep) * SCALE) / 10_000;
    }

    /// @notice Fixed-point exponentiation using binary exponentiation (square-and-multiply).
    /// @dev Computes base^exp in 128.128 fixed-point. base is 128.128, exp is a plain integer.
    /// @param base The base in 128.128 fixed-point
    /// @param exp The exponent (plain integer)
    /// @return result base^exp in 128.128 fixed-point
    function power(uint256 base, uint256 exp) internal pure returns (uint256 result) {
        result = SCALE; // 1.0
        if (exp == 0) return result;

        uint256 b = base;
        while (exp > 0) {
            if (exp & 1 == 1) {
                result = mulDiv(result, b, SCALE);
            }
            b = mulDiv(b, b, SCALE);
            exp >>= 1;
        }
    }

    /// @notice Find exponent e such that base^e <= target < base^(e+1).
    /// @dev Uses binary search. Both base and target are 128.128 fixed-point.
    function _findExponent(uint256 base, uint256 target) private pure returns (uint256 exp) {
        if (target < base) {
            // target < base^1, so exp = 0 (base^0 = SCALE = 1.0 <= target for target >= SCALE)
            return 0;
        }

        // First, find an upper bound by doubling
        uint256 lo = 0;
        uint256 hi = 1;
        uint256 powHi = base; // base^1

        while (powHi <= target) {
            lo = hi;
            hi = hi * 2;
            if (hi > 2 ** 23) {
                hi = 2 ** 23; // Max possible exponent
                break;
            }
            uint256 newPow = power(base, hi);
            if (newPow <= powHi) {
                // overflow in power, stop
                break;
            }
            powHi = newPow;
        }

        // Binary search between lo and hi
        while (lo < hi) {
            uint256 mid = (lo + hi + 1) / 2;
            uint256 powMid = power(base, mid);
            if (powMid <= target) {
                lo = mid;
            } else {
                hi = mid - 1;
            }
        }
        exp = lo;
    }

    /// @notice Multiply two 256-bit numbers and divide by a 256-bit number, rounding down.
    /// @dev Adapted from OpenZeppelin Math.mulDiv. Prevents intermediate overflow using 512-bit math.
    function mulDiv(uint256 a, uint256 b, uint256 denominator) internal pure returns (uint256 result) {
        require(denominator > 0, "BinMath: DIV_BY_ZERO");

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

        require(prod1 < denominator, "BinMath: MULDIV_OVERFLOW");

        uint256 remainder;
        assembly {
            remainder := mulmod(a, b, denominator)
            prod1 := sub(prod1, gt(remainder, prod0))
            prod0 := sub(prod0, remainder)
        }

        // All the modular inverse math intentionally uses wrapping arithmetic.
        unchecked {
            uint256 twos = denominator & (0 - denominator);
            assembly {
                denominator := div(denominator, twos)
                prod0 := div(prod0, twos)
                twos := add(div(sub(0, twos), twos), 1)
            }
            prod0 |= prod1 * twos;

            uint256 inverse = (3 * denominator) ^ 2;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;

            result = prod0 * inverse;
        }
    }
}
