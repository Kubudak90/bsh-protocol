// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BinMath} from "./BinMath.sol";

/// @title FixedPoint128
/// @notice 128.128 fixed-point arithmetic helpers.
/// @dev Q is the 128.128 fixed-point representation: upper 128 bits = integer, lower 128 bits = fraction.
///      Q = 1 << 128 represents 1.0.
library FixedPoint128 {
    uint256 internal constant Q128 = 1 << 128;

    /// @notice Multiply two 128.128 fixed-point numbers, rounding down.
    /// @param a First operand (128.128)
    /// @param b Second operand (128.128)
    /// @return result a * b in 128.128 fixed-point (rounded down)
    function mul(uint256 a, uint256 b) internal pure returns (uint256 result) {
        result = BinMath.mulDiv(a, b, Q128);
    }

    /// @notice Divide two 128.128 fixed-point numbers, rounding down.
    /// @param a Numerator (128.128)
    /// @param b Denominator (128.128), must be > 0
    /// @return result a / b in 128.128 fixed-point (rounded down)
    function div(uint256 a, uint256 b) internal pure returns (uint256 result) {
        require(b > 0, "FixedPoint128: DIV_BY_ZERO");
        result = BinMath.mulDiv(a, Q128, b);
    }

    /// @notice Multiply a uint128 amount by a 128.128 fixed-point price, rounding down.
    /// @dev Useful for computing amountOut = amountIn * price.
    /// @param amount A plain uint128 amount
    /// @param price A 128.128 fixed-point price
    /// @return result The product, as a plain uint256
    function mulAmount(uint128 amount, uint256 price) internal pure returns (uint256 result) {
        result = BinMath.mulDiv(uint256(amount), price, Q128);
    }

    /// @notice Divide a uint128 amount by a 128.128 fixed-point price, rounding down.
    /// @dev Useful for computing amountOut = amountIn / price.
    /// @param amount A plain uint128 amount
    /// @param price A 128.128 fixed-point price
    /// @return result The quotient, as a plain uint256
    function divAmount(uint128 amount, uint256 price) internal pure returns (uint256 result) {
        require(price > 0, "FixedPoint128: DIV_BY_ZERO");
        result = BinMath.mulDiv(uint256(amount), Q128, price);
    }

    /// @notice Multiply two uint256 values and divide by a third, rounding down.
    /// @dev Delegates to BinMath.mulDiv for overflow-safe 512-bit intermediate.
    function mulDiv(uint256 a, uint256 b, uint256 denominator) internal pure returns (uint256) {
        return BinMath.mulDiv(a, b, denominator);
    }
}
