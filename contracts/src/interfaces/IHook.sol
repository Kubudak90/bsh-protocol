// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PoolKey} from "./Types.sol";

/// @title IHook
/// @notice Interface for BSH Protocol hooks with 10 callback points.
/// @dev Hooks are organized in 4 tiers:
///      - Tier 0: View/Analytics (beforeInit, afterInit, afterSwap, onBinCross, afterMint, afterBurn)
///      - Tier 1: Fee Modification (getDynamicFee) + Tier 0
///      - Tier 2: Flow Control (beforeSwap, beforeMint, beforeBurn can reject) + Tier 1
///      - Tier 3: Delta Modification (afterSwap can return deltaOverride) + Tier 2
interface IHook {
    // ═══════════════ TIER 0+ (View/Analytics) ═══════════════

    /// @notice Called before a pool is initialized.
    /// @param sender The address that called initialize.
    /// @param key The pool key.
    /// @param activeBinId The initial active bin ID.
    /// @return The function selector to confirm the callback was handled.
    function beforeInitialize(
        address sender,
        PoolKey calldata key,
        uint24 activeBinId
    ) external returns (bytes4);

    /// @notice Called after a pool is initialized.
    /// @param sender The address that called initialize.
    /// @param key The pool key.
    /// @param activeBinId The initial active bin ID.
    /// @return The function selector to confirm the callback was handled.
    function afterInitialize(
        address sender,
        PoolKey calldata key,
        uint24 activeBinId
    ) external returns (bytes4);

    /// @notice Called after a swap is executed.
    /// @param sender The address that initiated the swap.
    /// @param key The pool key.
    /// @param swapForY True if swapping X for Y.
    /// @param amountIn The input amount.
    /// @param amountOut The output amount.
    /// @param activeBinId The active bin after the swap.
    /// @return selector The function selector.
    /// @return deltaOverride Tier 3 only: override for output delta. Must be 0 for Tier 0-2.
    function afterSwap(
        address sender,
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        uint128 amountOut,
        uint24 activeBinId
    ) external returns (bytes4 selector, int128 deltaOverride);

    /// @notice Called when the active bin changes during a swap.
    /// @dev BSH-specific callback not found in Uniswap v4 or Ekubo.
    /// @param key The pool key.
    /// @param fromBinId The bin being exited.
    /// @param toBinId The bin being entered.
    /// @param direction True if moving to higher bins, false if moving lower.
    /// @return The function selector.
    function onBinCross(
        PoolKey calldata key,
        uint24 fromBinId,
        uint24 toBinId,
        bool direction
    ) external returns (bytes4);

    /// @notice Called after liquidity is minted.
    /// @param sender The address that initiated the mint.
    /// @param key The pool key.
    /// @param binIds The bins that received liquidity.
    /// @param amounts The LP token amounts minted per bin.
    /// @return The function selector.
    function afterMint(
        address sender,
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) external returns (bytes4);

    /// @notice Called after liquidity is burned.
    /// @param sender The address that initiated the burn.
    /// @param key The pool key.
    /// @param binIds The bins from which liquidity was removed.
    /// @param amounts The LP token amounts burned per bin.
    /// @return The function selector.
    function afterBurn(
        address sender,
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) external returns (bytes4);

    // ═══════════════ TIER 1+ (Fee Modification) ═══════════════

    /// @notice Calculate a dynamic fee for a swap.
    /// @dev Only called if the hook has the getDynamicFee flag set (Tier 1+).
    ///      The returned fee overrides the pool's base fee.
    /// @param key The pool key.
    /// @param swapForY True if swapping X for Y.
    /// @param amountIn The input amount.
    /// @return fee The dynamic fee in basis points.
    function getDynamicFee(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn
    ) external view returns (uint24 fee);

    // ═══════════════ TIER 2+ (Flow Control) ═══════════════

    /// @notice Called before a swap is executed.
    /// @dev Tier 2+ hooks can reject swaps by returning proceed=false.
    /// @param sender The address that initiated the swap.
    /// @param key The pool key.
    /// @param swapForY True if swapping X for Y.
    /// @param amountIn The input amount.
    /// @param hookData Arbitrary data from the caller.
    /// @return selector The function selector.
    /// @return proceed If false, the swap is cancelled.
    /// @return feeOverride Optional fee override (0 = use default).
    function beforeSwap(
        address sender,
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        bytes calldata hookData
    ) external returns (bytes4 selector, bool proceed, uint24 feeOverride);

    /// @notice Called before liquidity is minted.
    /// @dev Tier 2+ hooks can reject mints by returning proceed=false.
    /// @param sender The address that initiated the mint.
    /// @param key The pool key.
    /// @param binIds The bins receiving liquidity.
    /// @param amounts The LP token amounts per bin.
    /// @param hookData Arbitrary data from the caller.
    /// @return selector The function selector.
    /// @return proceed If false, the mint is cancelled.
    function beforeMint(
        address sender,
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external returns (bytes4 selector, bool proceed);

    /// @notice Called before liquidity is burned.
    /// @dev Tier 2+ hooks can reject burns by returning proceed=false.
    /// @param sender The address that initiated the burn.
    /// @param key The pool key.
    /// @param binIds The bins from which liquidity is removed.
    /// @param amounts The LP token amounts per bin.
    /// @param hookData Arbitrary data from the caller.
    /// @return selector The function selector.
    /// @return proceed If false, the burn is cancelled.
    function beforeBurn(
        address sender,
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external returns (bytes4 selector, bool proceed);
}
