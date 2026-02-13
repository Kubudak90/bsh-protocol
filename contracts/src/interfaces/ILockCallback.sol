// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ILockCallback
/// @notice Interface that callers of PoolManager.lock() must implement.
interface ILockCallback {
    /// @notice Called by the PoolManager during lock().
    /// @dev The implementer should perform swaps/mints/burns and settle all deltas
    ///      before returning.
    /// @param data The data passed to PoolManager.lock().
    /// @return result Arbitrary return data.
    function lockCallback(bytes calldata data) external returns (bytes memory result);
}
