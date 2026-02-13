// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PoolKey} from "../interfaces/Types.sol";

/// @title PoolKeyLib
/// @notice Utility functions for PoolKey struct: hashing and validation.
library PoolKeyLib {
    /// @notice Compute a unique pool ID from a PoolKey by keccak256 hashing.
    /// @param key The pool key
    /// @return poolId The 32-byte unique pool identifier
    function toId(PoolKey memory key) internal pure returns (bytes32 poolId) {
        poolId = keccak256(abi.encode(key));
    }

    /// @notice Validate that a PoolKey meets all invariants.
    /// @dev Reverts if tokenX >= tokenY or binStep is out of range [1, 200].
    /// @param key The pool key to validate
    function validate(PoolKey memory key) internal pure {
        require(key.tokenX < key.tokenY, "PoolKeyLib: TOKENS_NOT_SORTED");
        require(
            key.binStep >= 1 && key.binStep <= 200,
            "PoolKeyLib: INVALID_BIN_STEP"
        );
    }
}
