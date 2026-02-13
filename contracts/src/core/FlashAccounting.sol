// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title FlashAccounting
/// @notice Tracks net token balance changes during a lock() using EIP-1153 transient storage.
/// @dev All deltas must net to zero before the lock is released.
///      Positive delta = caller owes tokens to the PoolManager.
///      Negative delta = PoolManager owes tokens to the caller.
///
///      Slot computation: slot = keccak256(CURRENCY_DELTA_PREFIX, token)
///      Uses tstore/tload assembly for EIP-1153 transient storage (Cancun+).
library FlashAccounting {
    /// @dev Prefix for transient storage slot computation.
    bytes32 private constant CURRENCY_DELTA_PREFIX = keccak256("BSH.FlashAccounting.CurrencyDelta");

    /// @notice Get the current delta for a token.
    /// @param token The token address.
    /// @return delta The net balance change (int256). Positive = owed to pool.
    function getCurrencyDelta(address token) internal view returns (int256 delta) {
        bytes32 slot = _slot(token);
        assembly {
            delta := tload(slot)
        }
    }

    /// @notice Update the delta for a token by adding a value.
    /// @param token The token address.
    /// @param delta The change to apply (can be positive or negative).
    function updateDelta(address token, int256 delta) internal {
        bytes32 slot = _slot(token);
        assembly {
            let current := tload(slot)
            let updated := add(current, delta)
            tstore(slot, updated)
        }
    }

    /// @notice Set the delta for a token to a specific value.
    /// @param token The token address.
    /// @param value The new delta value.
    function setDelta(address token, int256 value) internal {
        bytes32 slot = _slot(token);
        assembly {
            tstore(slot, value)
        }
    }

    /// @notice Verify that all deltas for the given tokens are zero (settled).
    /// @dev Reverts if any token has a non-zero delta.
    /// @param tokens Array of token addresses to check.
    function verifyAllSettled(address[] memory tokens) internal view {
        for (uint256 i = 0; i < tokens.length; i++) {
            int256 delta = getCurrencyDelta(tokens[i]);
            require(delta == 0, "FlashAccounting: UNSETTLED_DELTA");
        }
    }

    /// @dev Compute the transient storage slot for a given token.
    function _slot(address token) private pure returns (bytes32) {
        return keccak256(abi.encode(CURRENCY_DELTA_PREFIX, token));
    }
}
