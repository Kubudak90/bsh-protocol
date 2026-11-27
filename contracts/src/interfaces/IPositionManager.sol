// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PoolKey} from "./Types.sol";
import {DistributionLib} from "../libraries/DistributionLib.sol";

/// @title IPositionManager
/// @notice Interface for multi-bin LP position management.
interface IPositionManager {
    struct Position {
        bytes32 poolId;
        uint24[] binIds;
        uint256[] amounts;
        uint256 createdAt;
    }

    /// @notice Create a new multi-bin position using a distribution strategy.
    function createPosition(
        PoolKey calldata key,
        DistributionLib.Strategy strategy,
        uint256 binCount,
        uint128 maxAmountX,
        uint128 maxAmountY,
        uint256 deadline
    ) external returns (uint256 positionId);

    /// @notice Rebalance an existing position to a new strategy.
    function rebalance(
        uint256 positionId,
        DistributionLib.Strategy newStrategy,
        uint256 newBinCount,
        uint128 maxAmountX,
        uint128 maxAmountY
    ) external;

    /// @notice Close a position and remove all liquidity.
    function closePosition(uint256 positionId) external;

    /// @notice Get position details by ID.
    function getPosition(uint256 positionId) external view returns (Position memory);

    /// @notice Get all position IDs for a user.
    function getUserPositions(address user) external view returns (uint256[] memory);
}
