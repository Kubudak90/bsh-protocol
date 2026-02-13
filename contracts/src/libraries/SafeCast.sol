// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title SafeCast
/// @notice Safe casting between unsigned/signed integer sizes.
/// @dev Reverts on overflow or underflow.
library SafeCast {
    /// @notice Cast a uint256 to uint128, reverting on overflow.
    function toUint128(uint256 x) internal pure returns (uint128) {
        require(x <= type(uint128).max, "SafeCast: OVERFLOW_U128");
        return uint128(x);
    }

    /// @notice Cast a uint256 to uint24, reverting on overflow.
    function toUint24(uint256 x) internal pure returns (uint24) {
        require(x <= type(uint24).max, "SafeCast: OVERFLOW_U24");
        return uint24(x);
    }

    /// @notice Cast a uint256 to uint16, reverting on overflow.
    function toUint16(uint256 x) internal pure returns (uint16) {
        require(x <= type(uint16).max, "SafeCast: OVERFLOW_U16");
        return uint16(x);
    }

    /// @notice Cast an int256 to uint256, reverting if negative.
    function toUint256(int256 x) internal pure returns (uint256) {
        require(x >= 0, "SafeCast: NEGATIVE_TO_UINT");
        return uint256(x);
    }

    /// @notice Cast a uint256 to int256, reverting on overflow.
    function toInt256(uint256 x) internal pure returns (int256) {
        require(x <= uint256(type(int256).max), "SafeCast: OVERFLOW_I256");
        return int256(x);
    }

    /// @notice Cast a uint128 to int128, reverting on overflow.
    function toInt128(uint128 x) internal pure returns (int128) {
        require(x <= uint128(type(int128).max), "SafeCast: OVERFLOW_I128");
        return int128(x);
    }

    /// @notice Cast an int128 to uint128, reverting if negative.
    function toUint128FromInt(int128 x) internal pure returns (uint128) {
        require(x >= 0, "SafeCast: NEGATIVE_TO_U128");
        return uint128(x);
    }
}
