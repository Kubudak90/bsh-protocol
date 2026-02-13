// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IBinEngine
/// @notice Interface for the bin-based swap/mint/burn engine.
interface IBinEngine {
    /// @notice Execute a swap within a pool.
    /// @param poolId The unique pool identifier.
    /// @param swapForY True if swapping X for Y (selling X), false if swapping Y for X.
    /// @param amountIn The input token amount.
    /// @return amountOut The output token amount.
    /// @return newActiveBin The active bin ID after the swap.
    /// @return binsCrossed The number of bins crossed during the swap.
    function swap(
        bytes32 poolId,
        bool swapForY,
        uint128 amountIn
    ) external returns (uint128 amountOut, uint24 newActiveBin, uint24 binsCrossed);

    /// @notice Add liquidity to specific bins.
    /// @param poolId The unique pool identifier.
    /// @param binIds Array of bin IDs.
    /// @param amounts Array of LP token amounts to mint per bin.
    /// @param to The recipient of the LP tokens.
    /// @return amountX Total token X deposited.
    /// @return amountY Total token Y deposited.
    function mint(
        bytes32 poolId,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        address to
    ) external returns (uint128 amountX, uint128 amountY);

    /// @notice Remove liquidity from specific bins.
    /// @param poolId The unique pool identifier.
    /// @param binIds Array of bin IDs.
    /// @param amounts Array of LP token amounts to burn per bin.
    /// @param from The owner of the LP tokens.
    /// @return amountX Total token X withdrawn.
    /// @return amountY Total token Y withdrawn.
    function burn(
        bytes32 poolId,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        address from
    ) external returns (uint128 amountX, uint128 amountY);
}
