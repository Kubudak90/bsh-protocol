// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IBSHLPToken
/// @notice Interface for BSH LP tokens (ERC-1155 per-bin positions).
interface IBSHLPToken {
    /// @notice Mint LP tokens for a specific pool+bin.
    function mint(address to, bytes32 poolId, uint24 binId, uint256 amount) external;

    /// @notice Burn LP tokens for a specific pool+bin.
    function burn(address from, bytes32 poolId, uint24 binId, uint256 amount) external;

    /// @notice Get tokenId for a pool+bin.
    function getTokenId(bytes32 poolId, uint24 binId) external pure returns (uint256);

    /// @notice Total supply for a specific tokenId.
    function totalSupply(uint256 tokenId) external view returns (uint256);

    /// @notice Check if caller is authorized minter.
    function isMinter(address account) external view returns (bool);

    /// @notice Balance of an account for a tokenId.
    function balanceOf(address account, uint256 tokenId) external view returns (uint256);

    /// @notice Add an authorized minter. Only callable by owner.
    function addMinter(address minter) external;

    /// @notice Remove an authorized minter. Only callable by owner.
    function removeMinter(address minter) external;

    /// @notice ERC-1155 transfer for LP tokens.
    function safeTransferFrom(address from, address to, uint256 id, uint256 amount, bytes calldata data) external;

    /// @notice ERC-1155 approval.
    function setApprovalForAll(address operator, bool approved) external;
}
