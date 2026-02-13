// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Every pool is uniquely identified by its PoolKey.
/// @dev All fields are immutable once a pool is created.
struct PoolKey {
    address tokenX;  // Smaller address (sorted)
    address tokenY;  // Larger address (sorted)
    uint16 binStep;  // Bin width in basis points (1-200)
    address hook;    // Hook contract address (address(0) = no hook)
}
