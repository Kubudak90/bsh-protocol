// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BaseHook} from "../BaseHook.sol";
import {IHook} from "../../interfaces/IHook.sol";
import {IPoolManager} from "../../interfaces/IPoolManager.sol";
import {PoolKey} from "../../interfaces/Types.sol";
import {PoolKeyLib} from "../../libraries/PoolKeyLib.sol";

/// @title AutoRebalanceHook
/// @notice Monitors price movement and emits events when LP positions should be rebalanced.
/// @dev Tier 0 hook (trigger only). Uses `onBinCross` to detect when the active bin
///      has moved beyond a user-configured threshold relative to their position.
///
///      This hook does NOT execute the rebalance itself. Off-chain keepers watch for
///      `RebalanceNeeded` events and execute the actual rebalance transactions.
///
///      Flow:
///      1. User registers their position range and a bin threshold via `register()`.
///      2. On each bin cross, the hook checks if price moved beyond the threshold.
///      3. If so, it emits `RebalanceNeeded` with a suggested new range.
///      4. A keeper picks up the event and executes the rebalance.
///      5. The keeper calls `markRebalanced()` to update the hook state.
contract AutoRebalanceHook is BaseHook {
    using PoolKeyLib for PoolKey;

    // ═══════════════════ DATA STRUCTURES ═══════════════════

    /// @notice Configuration for a user's monitored position.
    /// @param lowerBinId Current position lower bound bin ID.
    /// @param upperBinId Current position upper bound bin ID.
    /// @param binThreshold Number of bins the price must move to trigger a rebalance event.
    /// @param lastRebalanceBin The active bin at the last rebalance (or registration).
    /// @param active Whether this monitoring config is active.
    struct RebalanceConfig {
        uint24 lowerBinId;
        uint24 upperBinId;
        uint24 binThreshold;
        uint24 lastRebalanceBin;
        bool active;
    }

    // ═══════════════════ STATE ═══════════════════

    /// @notice Registered positions: user => poolId => config.
    mapping(address => mapping(bytes32 => RebalanceConfig)) public configs;

    /// @notice Track registered users per pool for iteration during onBinCross.
    mapping(bytes32 poolId => address[]) public poolUsers;

    /// @notice Maximum number of users to check per onBinCross call (gas limit).
    /// @dev Prevents unbounded gas usage in the hook callback.
    uint256 public constant MAX_CHECK_PER_CALL = 50;

    // ═══════════════════ EVENTS ═══════════════════

    /// @notice Emitted when a user registers a position for rebalance monitoring.
    event PositionRegistered(
        address indexed user,
        bytes32 indexed poolId,
        uint24 lowerBin,
        uint24 upperBin,
        uint24 threshold
    );

    /// @notice Emitted when a user unregisters from rebalance monitoring.
    event PositionUnregistered(address indexed user, bytes32 indexed poolId);

    /// @notice Emitted when a position needs rebalancing due to price movement.
    /// @dev Off-chain keepers should watch for this event and execute the rebalance.
    event RebalanceNeeded(
        address indexed user,
        bytes32 indexed poolId,
        uint24 currentActiveBin,
        uint24 lastRebalanceBin,
        uint24 suggestedLower,
        uint24 suggestedUpper
    );

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    /// @param _poolManager The BSH Protocol PoolManager singleton.
    constructor(IPoolManager _poolManager) BaseHook(_poolManager) {}

    // ═══════════════════ USER FUNCTIONS ═══════════════════

    /// @notice Register a position for automatic rebalance monitoring.
    /// @dev If the user is already registered for this pool, their config is updated.
    ///      The `lastRebalanceBin` is set to the current active bin.
    /// @param poolId The pool identifier to monitor.
    /// @param lowerBinId Lower bound of the user's current position.
    /// @param upperBinId Upper bound of the user's current position.
    /// @param binThreshold Number of bins the price must move before triggering.
    function register(
        bytes32 poolId,
        uint24 lowerBinId,
        uint24 upperBinId,
        uint24 binThreshold
    ) external {
        require(upperBinId > lowerBinId, "AutoRebalance: INVALID_RANGE");
        require(binThreshold > 0, "AutoRebalance: ZERO_THRESHOLD");

        (uint24 activeBin,,,) = poolManager.getPool(poolId);

        RebalanceConfig storage config = configs[msg.sender][poolId];

        // If first registration for this pool, add to the user list
        if (!config.active) {
            poolUsers[poolId].push(msg.sender);
        }

        config.lowerBinId = lowerBinId;
        config.upperBinId = upperBinId;
        config.binThreshold = binThreshold;
        config.lastRebalanceBin = activeBin;
        config.active = true;

        emit PositionRegistered(msg.sender, poolId, lowerBinId, upperBinId, binThreshold);
    }

    /// @notice Unregister from automatic rebalance monitoring.
    /// @dev Marks the config as inactive. Does not remove from poolUsers array
    ///      to avoid costly array reshuffling; inactive configs are skipped during iteration.
    /// @param poolId The pool to unregister from.
    function unregister(bytes32 poolId) external {
        RebalanceConfig storage config = configs[msg.sender][poolId];
        require(config.active, "AutoRebalance: NOT_REGISTERED");

        config.active = false;

        emit PositionUnregistered(msg.sender, poolId);
    }

    /// @notice Update the bin threshold for an existing registration.
    /// @param poolId The pool identifier.
    /// @param newThreshold The new threshold in bins.
    function updateThreshold(bytes32 poolId, uint24 newThreshold) external {
        require(newThreshold > 0, "AutoRebalance: ZERO_THRESHOLD");
        RebalanceConfig storage config = configs[msg.sender][poolId];
        require(config.active, "AutoRebalance: NOT_REGISTERED");
        config.binThreshold = newThreshold;
    }

    /// @notice Mark a position as rebalanced after a keeper executes the rebalance.
    /// @dev In production, this should have access control (only approved keepers).
    ///      For this example, it is permissionless.
    /// @param poolId The pool identifier.
    /// @param user The user whose position was rebalanced.
    /// @param newLower The new lower bound bin ID after rebalance.
    /// @param newUpper The new upper bound bin ID after rebalance.
    function markRebalanced(bytes32 poolId, address user, uint24 newLower, uint24 newUpper) external {
        RebalanceConfig storage config = configs[user][poolId];
        require(config.active, "AutoRebalance: NOT_REGISTERED");

        (uint24 activeBin,,,) = poolManager.getPool(poolId);
        config.lowerBinId = newLower;
        config.upperBinId = newUpper;
        config.lastRebalanceBin = activeBin;
    }

    // ═══════════════════ HOOK CALLBACKS ═══════════════════

    /// @notice Check if any registered positions need rebalancing when bins are crossed.
    /// @dev Iterates over registered users (up to MAX_CHECK_PER_CALL) and emits
    ///      `RebalanceNeeded` for each position where the price has moved beyond
    ///      the configured threshold.
    /// @param key The pool key.
    /// @param toBinId The bin that was just entered.
    /// @return The function selector confirming the callback was handled.
    function onBinCross(
        PoolKey calldata key,
        uint24, /* fromBinId */
        uint24 toBinId,
        bool /* direction */
    ) external override onlyPoolManager returns (bytes4) {
        bytes32 poolId = key.toId();
        address[] storage users = poolUsers[poolId];

        uint256 count = users.length;
        if (count > MAX_CHECK_PER_CALL) count = MAX_CHECK_PER_CALL;

        for (uint256 i = 0; i < count; i++) {
            RebalanceConfig storage config = configs[users[i]][poolId];

            if (!config.active) continue;

            // Calculate how many bins the price has moved since last rebalance
            uint24 movement;
            if (toBinId > config.lastRebalanceBin) {
                movement = toBinId - config.lastRebalanceBin;
            } else {
                movement = config.lastRebalanceBin - toBinId;
            }

            if (movement >= config.binThreshold) {
                // Calculate a suggested new range centered on the current price
                uint24 rangeWidth = config.upperBinId - config.lowerBinId;
                uint24 halfRange = rangeWidth / 2;

                uint24 suggestedLower = toBinId > halfRange ? toBinId - halfRange : 0;
                uint24 suggestedUpper = toBinId + halfRange;

                emit RebalanceNeeded(
                    users[i],
                    poolId,
                    toBinId,
                    config.lastRebalanceBin,
                    suggestedLower,
                    suggestedUpper
                );
            }
        }

        return IHook.onBinCross.selector;
    }

    // ═══════════════════ VIEW FUNCTIONS ═══════════════════

    /// @notice Get the rebalance config for a user on a specific pool.
    /// @param user The user address.
    /// @param poolId The pool identifier.
    /// @return The RebalanceConfig struct.
    function getConfig(address user, bytes32 poolId) external view returns (RebalanceConfig memory) {
        return configs[user][poolId];
    }

    /// @notice Get the number of registered users for a pool.
    /// @param poolId The pool identifier.
    /// @return The count of registered users (includes inactive ones).
    function getPoolUsersCount(bytes32 poolId) external view returns (uint256) {
        return poolUsers[poolId].length;
    }

    /// @notice Check if a user's position currently needs rebalancing.
    /// @param user The user address.
    /// @param poolId The pool identifier.
    /// @return True if the price has moved beyond the configured threshold.
    function needsRebalance(address user, bytes32 poolId) external view returns (bool) {
        RebalanceConfig memory config = configs[user][poolId];
        if (!config.active) return false;

        (uint24 activeBin,,,) = poolManager.getPool(poolId);

        uint24 movement;
        if (activeBin > config.lastRebalanceBin) {
            movement = activeBin - config.lastRebalanceBin;
        } else {
            movement = config.lastRebalanceBin - activeBin;
        }

        return movement >= config.binThreshold;
    }
}
