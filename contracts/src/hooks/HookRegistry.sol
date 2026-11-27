// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHookRegistry} from "../interfaces/IHookRegistry.sol";

/// @title HookRegistry
/// @notice Registry for Tier 2-3 hooks that require governance approval.
/// @dev Tier 0-1 hooks are permissionless and rely solely on address-based flags.
///      Tier 2-3 hooks must be registered here and approved by governance before
///      they can be used in pool creation. A timelock delay ensures community
///      review before activation.
contract HookRegistry is IHookRegistry {
    // ═══════════════════ DATA STRUCTURES ═══════════════════

    struct HookRegistration {
        uint8 tier;               // Hook tier (2 or 3)
        bool approved;            // Whether the hook is currently approved
        uint256 registrationTime; // Timestamp when the hook was registered
        address registeredBy;     // Address that registered the hook
    }

    // ═══════════════════ STATE ═══════════════════

    /// @notice Mapping of hook address to its registration info.
    mapping(address hook => HookRegistration) public registrations;

    /// @notice Governance address that can register/revoke hooks.
    address public governance;

    /// @notice Timelock duration before a newly registered hook becomes approved.
    uint256 public timelockDuration = 2 days;

    // ═══════════════════ EVENTS ═══════════════════

    event HookRegistered(address indexed hook, uint8 tier, address registeredBy);
    event HookApproved(address indexed hook, uint8 tier);
    event HookRevoked(address indexed hook);
    event GovernanceTransferred(address indexed oldGovernance, address indexed newGovernance);
    event TimelockDurationUpdated(uint256 oldDuration, uint256 newDuration);

    // ═══════════════════ MODIFIERS ═══════════════════

    modifier onlyGovernance() {
        require(msg.sender == governance, "HookRegistry: NOT_GOVERNANCE");
        _;
    }

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    constructor(address _governance) {
        require(_governance != address(0), "HookRegistry: ZERO_GOVERNANCE");
        governance = _governance;
    }

    // ═══════════════════ REGISTRATION ═══════════════════

    /// @notice Register a Tier 2-3 hook. Starts a timelock period before approval.
    /// @param hook The hook contract address.
    /// @param tier The hook tier (must be 2 or 3).
    function registerHook(address hook, uint8 tier) external onlyGovernance {
        require(hook != address(0), "HookRegistry: ZERO_HOOK_ADDRESS");
        require(tier >= 2 && tier <= 3, "HookRegistry: INVALID_TIER");
        require(registrations[hook].registrationTime == 0, "HookRegistry: ALREADY_REGISTERED");

        registrations[hook] = HookRegistration({
            tier: tier,
            approved: false,
            registrationTime: block.timestamp,
            registeredBy: msg.sender
        });

        emit HookRegistered(hook, tier, msg.sender);
    }

    /// @notice Approve a registered hook after the timelock has elapsed.
    /// @dev Can be called by anyone once the timelock has passed.
    /// @param hook The hook contract address to approve.
    function approveHook(address hook) external {
        HookRegistration storage reg = registrations[hook];
        require(reg.registrationTime > 0, "HookRegistry: NOT_REGISTERED");
        require(!reg.approved, "HookRegistry: ALREADY_APPROVED");
        require(
            block.timestamp >= reg.registrationTime + timelockDuration,
            "HookRegistry: TIMELOCK_NOT_ELAPSED"
        );

        reg.approved = true;

        emit HookApproved(hook, reg.tier);
    }

    /// @notice Revoke an approved hook (emergency action by governance).
    /// @param hook The hook contract address to revoke.
    function revokeHook(address hook) external onlyGovernance {
        HookRegistration storage reg = registrations[hook];
        require(reg.registrationTime > 0, "HookRegistry: NOT_REGISTERED");

        delete registrations[hook];

        emit HookRevoked(hook);
    }

    // ═══════════════════ VIEW ═══════════════════

    /// @notice Check if a hook is approved for use.
    /// @param hook The hook contract address.
    /// @return True if the hook is registered and approved.
    function isApproved(address hook) external view returns (bool) {
        return registrations[hook].approved;
    }

    /// @notice Get the tier of a registered hook.
    /// @param hook The hook contract address.
    /// @return The hook's tier. Returns 0 if not registered.
    function getHookTier(address hook) external view returns (uint8) {
        return registrations[hook].tier;
    }

    // ═══════════════════ GOVERNANCE ═══════════════════

    /// @notice Transfer governance to a new address.
    /// @param newGovernance The new governance address.
    function transferGovernance(address newGovernance) external onlyGovernance {
        require(newGovernance != address(0), "HookRegistry: ZERO_GOVERNANCE");
        emit GovernanceTransferred(governance, newGovernance);
        governance = newGovernance;
    }

    /// @notice Update the timelock duration for new registrations.
    /// @param newDuration The new timelock duration in seconds.
    function setTimelockDuration(uint256 newDuration) external onlyGovernance {
        emit TimelockDurationUpdated(timelockDuration, newDuration);
        timelockDuration = newDuration;
    }
}
