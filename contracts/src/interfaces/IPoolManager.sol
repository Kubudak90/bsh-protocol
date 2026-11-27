// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PoolKey} from "./Types.sol";

/// @title IPoolManager
/// @notice Interface for the BSH Protocol singleton pool manager.
/// @dev All pool operations (swap, mint, burn) must be executed inside a lock() callback.
interface IPoolManager {
    // ═══════════════════════ EVENTS ═══════════════════════

    event PoolInitialized(
        bytes32 indexed poolId,
        address indexed tokenX,
        address indexed tokenY,
        uint16 binStep,
        uint24 activeBinId,
        uint24 baseFee,
        address hook
    );

    event Swap(
        bytes32 indexed poolId,
        address indexed sender,
        bool swapForY,
        uint128 amountIn,
        uint128 amountOut,
        uint24 activeBinId
    );

    event Mint(
        bytes32 indexed poolId,
        address indexed sender,
        uint24[] binIds,
        uint256[] amounts,
        uint128 totalX,
        uint128 totalY
    );

    event Burn(
        bytes32 indexed poolId,
        address indexed sender,
        uint24[] binIds,
        uint256[] amounts,
        uint128 totalX,
        uint128 totalY
    );

    // ═══════════════════ POOL LIFECYCLE ═══════════════════

    /// @notice Initialize a new pool.
    /// @param key The pool key identifying the pair, binStep, and hook.
    /// @param activeBinId The initial active bin ID (determines starting price).
    /// @param baseFee The base swap fee in basis points (1 - 10000).
    /// @return poolId The unique pool identifier.
    function initialize(
        PoolKey calldata key,
        uint24 activeBinId,
        uint24 baseFee
    ) external returns (bytes32 poolId);

    // ═══════════════════ LOCK MECHANISM ═══════════════════

    /// @notice Acquire an exclusive lock and execute operations via callback.
    /// @dev The caller must implement ILockCallback. All currency deltas must
    ///      net to zero before the lock is released.
    /// @param data Arbitrary data passed through to the callback.
    /// @return result The return data from the callback.
    function lock(bytes calldata data) external returns (bytes memory result);

    // ═══════════════════ CORE OPERATIONS ═══════════════════
    // (Only callable inside a lock callback)

    /// @notice Execute a swap on a pool.
    /// @param key The pool key.
    /// @param swapForY True if swapping token X for token Y, false otherwise.
    /// @param amountIn The input amount.
    /// @param hookData Arbitrary data forwarded to hook callbacks.
    /// @return deltaX The net change in token X (positive = owed to pool).
    /// @return deltaY The net change in token Y (positive = owed to pool).
    function swap(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        bytes calldata hookData
    ) external returns (int128 deltaX, int128 deltaY);

    /// @notice Add liquidity to specific bins.
    /// @param key The pool key.
    /// @param binIds Array of bin IDs to add liquidity to.
    /// @param amounts Array of liquidity amounts (LP token amounts) per bin.
    /// @param hookData Arbitrary data forwarded to hook callbacks.
    /// @return deltaX The net change in token X (positive = owed to pool).
    /// @return deltaY The net change in token Y (positive = owed to pool).
    function mint(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external returns (int128 deltaX, int128 deltaY);

    /// @notice Remove liquidity from specific bins.
    /// @param key The pool key.
    /// @param binIds Array of bin IDs to remove liquidity from.
    /// @param amounts Array of LP token amounts to burn per bin.
    /// @param hookData Arbitrary data forwarded to hook callbacks.
    /// @return deltaX The net change in token X (negative = owed to caller).
    /// @return deltaY The net change in token Y (negative = owed to caller).
    function burn(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external returns (int128 deltaX, int128 deltaY);

    // ═══════════════════ SETTLEMENT ═══════════════════

    /// @notice Settle a positive delta by transferring tokens to the PoolManager.
    /// @dev The caller must have already transferred tokens. This records the payment.
    /// @param token The token address to settle.
    /// @return paid The amount that was paid (balance increase).
    function settle(address token) external returns (uint256 paid);

    /// @notice Withdraw tokens owed by the PoolManager to the caller.
    /// @param token The token address.
    /// @param to The recipient address.
    /// @param amount The amount to withdraw.
    function take(address token, address to, uint256 amount) external;

    // ═══════════════════ VIEW FUNCTIONS ═══════════════════

    /// @notice Get the state of a pool.
    /// @param poolId The pool identifier.
    /// @return activeBinId The current active bin ID.
    /// @return baseFee The base swap fee.
    /// @return protocolFee The protocol fee share.
    /// @return initialized Whether the pool is initialized.
    function getPool(bytes32 poolId)
        external
        view
        returns (uint24 activeBinId, uint24 baseFee, uint24 protocolFee, bool initialized);

    /// @notice Get the reserves and supply of a specific bin.
    /// @param poolId The pool identifier.
    /// @param binId The bin ID.
    /// @return reserveX The token X reserve in this bin.
    /// @return reserveY The token Y reserve in this bin.
    /// @return totalSupply The total LP token supply for this bin.
    function getBin(bytes32 poolId, uint24 binId)
        external
        view
        returns (uint128 reserveX, uint128 reserveY, uint256 totalSupply);

    /// @notice Get the PoolKey for a given pool ID.
    /// @param poolId The pool identifier.
    /// @return The PoolKey associated with the pool ID.
    function getPoolKey(bytes32 poolId) external view returns (PoolKey memory);

    /// @notice Get all initialized pool IDs.
    /// @return Array of all pool IDs.
    function getAllPools() external view returns (bytes32[] memory);
}
