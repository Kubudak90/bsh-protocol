// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IHookRegistry
/// @notice Interface for the HookRegistry that governs Tier 2-3 hooks.
interface IHookRegistry {
    /// @notice Check if a hook is approved for Tier 2-3 usage.
    function isApproved(address hook) external view returns (bool);
}
