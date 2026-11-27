// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IBSHLPToken} from "../interfaces/IBSHLPToken.sol";

/// @title BSHLPToken
/// @notice Minimal ERC-1155 LP token for BSH Protocol.
/// @dev Each tokenId represents a specific (poolId, binId) pair.
///      Only authorized minters (PoolManager/PositionManager) can mint/burn.
contract BSHLPToken is IBSHLPToken {
    // ═══════════════════ OWNERSHIP ═══════════════════

    address public owner;

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    error NotOwner();
    error NotMinter();
    error InsufficientBalance();
    error TransferToZeroAddress();
    error NotApproved();

    // ═══════════════════ ERC-1155 STATE ═══════════════════

    mapping(address => mapping(uint256 => uint256)) public balanceOf;
    mapping(address => mapping(address => bool)) public isApprovedForAll;
    mapping(address => bool) public isMinter;
    mapping(uint256 => uint256) public totalSupply;

    event MinterAdded(address indexed minter);
    event MinterRemoved(address indexed minter);
    event TransferSingle(
        address indexed operator,
        address indexed from,
        address indexed to,
        uint256 id,
        uint256 value
    );
    event ApprovalForAll(address indexed account, address indexed operator, bool approved);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    constructor(address _owner) {
        owner = _owner;
        emit OwnershipTransferred(address(0), _owner);
    }

    // ═══════════════════ OWNERSHIP ═══════════════════

    function transferOwnership(address newOwner) external onlyOwner {
        address previousOwner = owner;
        owner = newOwner;
        emit OwnershipTransferred(previousOwner, newOwner);
    }

    // ═══════════════════ MINTER MANAGEMENT ═══════════════════

    function addMinter(address minter) external onlyOwner {
        isMinter[minter] = true;
        emit MinterAdded(minter);
    }

    function removeMinter(address minter) external onlyOwner {
        isMinter[minter] = false;
        emit MinterRemoved(minter);
    }

    modifier onlyMinter() {
        if (!isMinter[msg.sender]) revert NotMinter();
        _;
    }

    // ═══════════════════ MINT / BURN ═══════════════════

    function mint(address to, bytes32 poolId, uint24 binId, uint256 amount) external onlyMinter {
        if (to == address(0)) revert TransferToZeroAddress();
        uint256 tokenId = getTokenId(poolId, binId);
        totalSupply[tokenId] += amount;
        balanceOf[to][tokenId] += amount;
        emit TransferSingle(msg.sender, address(0), to, tokenId, amount);
    }

    function burn(address from, bytes32 poolId, uint24 binId, uint256 amount) external onlyMinter {
        uint256 tokenId = getTokenId(poolId, binId);
        if (balanceOf[from][tokenId] < amount) revert InsufficientBalance();
        unchecked {
            balanceOf[from][tokenId] -= amount;
            totalSupply[tokenId] -= amount;
        }
        emit TransferSingle(msg.sender, from, address(0), tokenId, amount);
    }

    // ═══════════════════ ERC-1155 VIEW ═══════════════════

    function getTokenId(bytes32 poolId, uint24 binId) public pure returns (uint256) {
        return uint256(keccak256(abi.encodePacked(poolId, binId)));
    }

    function balanceOfBatch(
        address[] calldata accounts,
        uint256[] calldata ids
    ) external view returns (uint256[] memory) {
        require(accounts.length == ids.length, "BSHLP: LENGTH_MISMATCH");
        uint256[] memory batchBalances = new uint256[](accounts.length);
        for (uint256 i = 0; i < accounts.length; ++i) {
            batchBalances[i] = balanceOf[accounts[i]][ids[i]];
        }
        return batchBalances;
    }

    // ═══════════════════ ERC-1155 TRANSFER ═══════════════════

    function setApprovalForAll(address operator, bool approved) external {
        isApprovedForAll[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    function safeTransferFrom(
        address from,
        address to,
        uint256 id,
        uint256 amount,
        bytes calldata /*data*/
    ) external {
        if (from != msg.sender && !isApprovedForAll[from][msg.sender]) revert NotApproved();
        if (to == address(0)) revert TransferToZeroAddress();
        if (balanceOf[from][id] < amount) revert InsufficientBalance();
        unchecked {
            balanceOf[from][id] -= amount;
            balanceOf[to][id] += amount;
        }
        emit TransferSingle(msg.sender, from, to, id, amount);
    }

    function safeBatchTransferFrom(
        address from,
        address to,
        uint256[] calldata ids,
        uint256[] calldata amounts,
        bytes calldata /*data*/
    ) external {
        if (from != msg.sender && !isApprovedForAll[from][msg.sender]) revert NotApproved();
        if (to == address(0)) revert TransferToZeroAddress();
        require(ids.length == amounts.length, "BSHLP: LENGTH_MISMATCH");
        for (uint256 i = 0; i < ids.length; ++i) {
            uint256 id = ids[i];
            uint256 amount = amounts[i];
            if (balanceOf[from][id] < amount) revert InsufficientBalance();
            unchecked {
                balanceOf[from][id] -= amount;
                balanceOf[to][id] += amount;
            }
        }
        // Batch transfer event omitted for simplicity
    }
}
