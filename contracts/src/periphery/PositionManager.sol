// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPoolManager} from "../interfaces/IPoolManager.sol";
import {ILockCallback} from "../interfaces/ILockCallback.sol";
import {PoolKey} from "../interfaces/Types.sol";
import {IPositionManager} from "../interfaces/IPositionManager.sol";
import {DistributionLib} from "../libraries/DistributionLib.sol";
import {IBSHLPToken} from "../interfaces/IBSHLPToken.sol";
import {SafeERC20} from "../libraries/SafeERC20.sol";

/// @title PositionManager
/// @notice Manages multi-bin LP positions with automatic distribution strategies.
/// @dev Uses PoolManager lock() for atomic multi-bin mint/burn.
contract PositionManager is IPositionManager, ILockCallback {
    // ═══════════════════ STATE ═══════════════════

    IPoolManager public immutable poolManager;
    IBSHLPToken public immutable lpToken;

    uint256 public nextPositionId;
    mapping(uint256 => Position) public positions;
    mapping(address => uint256[]) public userPositions;
    mapping(uint256 => address) public positionOwner;

    uint8 constant OP_CREATE = 1;
    uint8 constant OP_REBALANCE = 2;
    uint8 constant OP_CLOSE = 3;
    uint256 constant Q128 = 1 << 128;

    // ═══════════════════ EVENTS ═══════════════════

    event PositionCreated(
        uint256 indexed positionId,
        address indexed owner,
        bytes32 indexed poolId,
        DistributionLib.Strategy strategy
    );
    event PositionRebalanced(uint256 indexed positionId, DistributionLib.Strategy newStrategy);
    event PositionClosed(uint256 indexed positionId);

    // ═══════════════════ ERRORS ═══════════════════

    error NotPoolManager();
    error PositionNotFound();
    error NotPositionOwner();
    error Expired();
    error InvalidOp();

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    constructor(IPoolManager _poolManager, IBSHLPToken _lpToken) {
        poolManager = _poolManager;
        lpToken = _lpToken;
    }

    // ═══════════════════ MODIFIERS ═══════════════════

    modifier checkDeadline(uint256 deadline) {
        if (block.timestamp > deadline) revert Expired();
        _;
    }

    // ═══════════════════ EXTERNAL FUNCTIONS ═══════════════════

    function createPosition(
        PoolKey calldata key,
        DistributionLib.Strategy strategy,
        uint256 binCount,
        uint128 maxAmountX,
        uint128 maxAmountY,
        uint256 deadline
    ) external checkDeadline(deadline) returns (uint256 positionId) {
        positionId = nextPositionId++;

        bytes memory result = poolManager.lock(
            abi.encode(
                OP_CREATE,
                msg.sender,
                key,
                strategy,
                binCount,
                maxAmountX,
                maxAmountY,
                positionId
            )
        );

        (
            uint128 amountX,
            uint128 amountY,
            uint24[] memory binIds,
            uint256[] memory amounts
        ) = abi.decode(result, (uint128, uint128, uint24[], uint256[]));

        // Verify slippage
        if (amountX > maxAmountX) revert InsufficientX();
        if (amountY > maxAmountY) revert InsufficientY();

        bytes32 poolId = keccak256(abi.encode(key));
        positions[positionId] = Position({
            poolId: poolId,
            binIds: binIds,
            amounts: amounts,
            createdAt: block.timestamp
        });
        positionOwner[positionId] = msg.sender;
        userPositions[msg.sender].push(positionId);

        emit PositionCreated(positionId, msg.sender, poolId, strategy);
    }

    error InsufficientX();
    error InsufficientY();

    function rebalance(
        uint256 positionId,
        DistributionLib.Strategy newStrategy,
        uint256 newBinCount,
        uint128 maxAmountX,
        uint128 maxAmountY
    ) external {
        Position storage pos = positions[positionId];
        if (pos.createdAt == 0) revert PositionNotFound();
        if (positionOwner[positionId] != msg.sender) revert NotPositionOwner();

        bytes memory result = poolManager.lock(
            abi.encode(OP_REBALANCE, msg.sender, positionId, newStrategy, newBinCount, maxAmountX, maxAmountY)
        );

        (uint128 amountX, uint128 amountY) = abi.decode(result, (uint128, uint128));
        if (amountX > maxAmountX) revert InsufficientX();
        if (amountY > maxAmountY) revert InsufficientY();

        emit PositionRebalanced(positionId, newStrategy);
    }

    function closePosition(uint256 positionId) external {
        Position storage pos = positions[positionId];
        if (pos.createdAt == 0) revert PositionNotFound();
        if (positionOwner[positionId] != msg.sender) revert NotPositionOwner();

        poolManager.lock(abi.encode(OP_CLOSE, msg.sender, positionId));

        delete positions[positionId];
        delete positionOwner[positionId];
        emit PositionClosed(positionId);
    }

    // ═══════════════════ LOCK CALLBACK ═══════════════════

    function lockCallback(bytes calldata data) external override returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert NotPoolManager();

        (uint8 op, address sender_) = abi.decode(data, (uint8, address));

        if (op == OP_CREATE) {
            return _executeCreate(data);
        } else if (op == OP_REBALANCE) {
            return _executeRebalance(data);
        } else if (op == OP_CLOSE) {
            return _executeClose(data);
        }

        revert InvalidOp();
    }

    // ═══════════════════ INTERNAL: CREATE ═══════════════════

    function _executeCreate(bytes calldata data) internal returns (bytes memory) {
        (
            uint8 op_,
            address sender,
            PoolKey memory key,
            DistributionLib.Strategy strategy,
            uint256 binCount,
            uint128 maxAmountX,
            uint128 maxAmountY,
            uint256 positionId_
        ) = abi.decode(
            data,
            (uint8, address, PoolKey, DistributionLib.Strategy, uint256, uint128, uint128, uint256)
        );
        (op_, sender, key, strategy, binCount, maxAmountX, maxAmountY, positionId_);

        (uint24 activeBinId,,,) = poolManager.getPool(keccak256(abi.encode(key)));

        DistributionLib.Distribution memory dist = DistributionLib.compute(
            strategy, activeBinId, 0, binCount
        );

        // Scale ratios by a default total LP amount (1e18) to get per-bin amounts
        uint256 totalLpAmount = 1e18;
        uint256[] memory amounts = new uint256[](dist.binIds.length);
        for (uint256 i = 0; i < dist.binIds.length; i++) {
            amounts[i] = (dist.ratios[i] * totalLpAmount) / Q128;
            if (amounts[i] == 0) amounts[i] = 1; // Minimum 1 LP token
        }

        (int128 deltaX, int128 deltaY) = poolManager.mint(key, dist.binIds, amounts, "");

        // Transfer LP tokens from PositionManager to sender
        bytes32 poolId = keccak256(abi.encode(key));
        for (uint256 i = 0; i < dist.binIds.length; i++) {
            uint256 tokenId = lpToken.getTokenId(poolId, dist.binIds[i]);
            uint256 balance = lpToken.balanceOf(address(this), tokenId);
            if (balance > 0) {
                lpToken.safeTransferFrom(address(this), sender, tokenId, balance, "");
            }
        }

        // Settle deltas: transfer tokens from sender to PoolManager
        if (deltaX > 0) {
            _settleToken(sender, key.tokenX, uint128(deltaX));
        }
        if (deltaY > 0) {
            _settleToken(sender, key.tokenY, uint128(deltaY));
        }

        return abi.encode(
            uint128(deltaX > 0 ? uint128(deltaX) : 0),
            uint128(deltaY > 0 ? uint128(deltaY) : 0),
            dist.binIds,
            amounts
        );
    }

    // ═══════════════════ INTERNAL: REBALANCE ═══════════════════

    function _executeRebalance(bytes calldata data) internal returns (bytes memory) {
        (
            address sender,
            uint256 positionId,
            DistributionLib.Strategy newStrategy,
            uint256 newBinCount,
            uint128 maxAmountX,
            uint128 maxAmountY
        ) = abi.decode(data, (address, uint256, DistributionLib.Strategy, uint256, uint128, uint128));

        Position storage pos = positions[positionId];
        bytes32 poolId = pos.poolId;
        PoolKey memory key = poolManager.getPoolKey(poolId);

        // 1. Pull old LP tokens from user
        for (uint256 i = 0; i < pos.binIds.length; i++) {
            uint256 tokenId = lpToken.getTokenId(poolId, pos.binIds[i]);
            lpToken.safeTransferFrom(sender, address(this), tokenId, pos.amounts[i], "");
        }

        // 2. Burn old position
        (int128 burnDeltaX, int128 burnDeltaY) = poolManager.burn(key, pos.binIds, pos.amounts, "");
        uint128 burnX = burnDeltaX < 0 ? uint128(-burnDeltaX) : 0;
        uint128 burnY = burnDeltaY < 0 ? uint128(-burnDeltaY) : 0;
        if (burnX > 0) poolManager.take(key.tokenX, address(this), burnX);
        if (burnY > 0) poolManager.take(key.tokenY, address(this), burnY);

        // 3. Compute new distribution
        (uint24 activeBinId,,,) = poolManager.getPool(poolId);
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            newStrategy, activeBinId, 0, newBinCount
        );
        uint256 totalLpAmount = 1e18;
        uint256[] memory newAmounts = new uint256[](dist.binIds.length);
        for (uint256 i = 0; i < dist.binIds.length; i++) {
            newAmounts[i] = (dist.ratios[i] * totalLpAmount) / Q128;
            if (newAmounts[i] == 0) newAmounts[i] = 1;
        }

        // 4. Mint new position
        (int128 mintDeltaX, int128 mintDeltaY) = poolManager.mint(key, dist.binIds, newAmounts, "");
        uint128 mintX = mintDeltaX > 0 ? uint128(mintDeltaX) : 0;
        uint128 mintY = mintDeltaY > 0 ? uint128(mintDeltaY) : 0;

        // 5. Settle mint using burn proceeds first, then pull from user
        if (mintX > 0) {
            uint128 fromSelf = burnX >= mintX ? mintX : burnX;
            uint128 fromUser = mintX > burnX ? mintX - burnX : 0;
            if (fromSelf > 0) {
                SafeERC20.safeTransfer(key.tokenX, address(poolManager), fromSelf);
                poolManager.settle(key.tokenX);
            }
            if (fromUser > 0) {
                SafeERC20.safeTransferFrom(key.tokenX, sender, address(poolManager), fromUser);
                poolManager.settle(key.tokenX);
            }
        }
        if (mintY > 0) {
            uint128 fromSelf = burnY >= mintY ? mintY : burnY;
            uint128 fromUser = mintY > burnY ? mintY - burnY : 0;
            if (fromSelf > 0) {
                SafeERC20.safeTransfer(key.tokenY, address(poolManager), fromSelf);
                poolManager.settle(key.tokenY);
            }
            if (fromUser > 0) {
                SafeERC20.safeTransferFrom(key.tokenY, sender, address(poolManager), fromUser);
                poolManager.settle(key.tokenY);
            }
        }

        // 6. Transfer new LP tokens to sender
        for (uint256 i = 0; i < dist.binIds.length; i++) {
            uint256 tokenId = lpToken.getTokenId(poolId, dist.binIds[i]);
            uint256 balance = lpToken.balanceOf(address(this), tokenId);
            if (balance > 0) {
                lpToken.safeTransferFrom(address(this), sender, tokenId, balance, "");
            }
        }

        // 7. Return excess tokens to sender
        if (burnX > mintX) {
            SafeERC20.safeTransfer(key.tokenX, sender, burnX - mintX);
        }
        if (burnY > mintY) {
            SafeERC20.safeTransfer(key.tokenY, sender, burnY - mintY);
        }

        // 8. Update position
        pos.binIds = dist.binIds;
        pos.amounts = newAmounts;

        return abi.encode(mintX, mintY);
    }

    // ═══════════════════ INTERNAL: CLOSE ═══════════════════

    function _executeClose(bytes calldata data) internal returns (bytes memory) {
        (
            address sender,
            uint256 positionId
        ) = abi.decode(data, (address, uint256));

        Position storage pos = positions[positionId];
        bytes32 poolId = pos.poolId;
        PoolKey memory key = poolManager.getPoolKey(poolId);

        // 1. Pull LP tokens from user
        for (uint256 i = 0; i < pos.binIds.length; i++) {
            uint256 tokenId = lpToken.getTokenId(poolId, pos.binIds[i]);
            lpToken.safeTransferFrom(sender, address(this), tokenId, pos.amounts[i], "");
        }

        // 2. Burn position
        (int128 deltaX, int128 deltaY) = poolManager.burn(key, pos.binIds, pos.amounts, "");

        // 3. Take underlying tokens and send to user
        uint128 amountX = deltaX < 0 ? uint128(-deltaX) : 0;
        uint128 amountY = deltaY < 0 ? uint128(-deltaY) : 0;
        if (amountX > 0) poolManager.take(key.tokenX, sender, amountX);
        if (amountY > 0) poolManager.take(key.tokenY, sender, amountY);

        return abi.encode(amountX, amountY);
    }

    // ═══════════════════ INTERNAL: SETTLE ═══════════════════

    function _settleToken(address sender, address token, uint128 amount) internal {
        SafeERC20.safeTransferFrom(token, sender, address(poolManager), amount);
        poolManager.settle(token);
    }

    // ═══════════════════ VIEW FUNCTIONS ═══════════════════

    function getPosition(uint256 positionId) external view returns (Position memory) {
        return positions[positionId];
    }

    function getUserPositions(address user) external view returns (uint256[] memory) {
        return userPositions[user];
    }
}
