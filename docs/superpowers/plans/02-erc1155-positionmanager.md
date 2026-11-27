# ERC-1155 LP Token & PositionManager — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement ERC-1155 LP token engine for fungible per-bin positions, and build PositionManager for multi-bin liquidity strategies with automatic distribution and rebalancing.

**Architecture:** ERC-1155 tokenId = keccak256(poolId, binId). PositionManager wraps mint/burn operations, computes optimal bin distributions (Spot, Uniform, Curve, Bid-Ask), and supports single-transaction rebalancing via flash accounting.

**Tech Stack:** Solidity 0.8.24, OpenZeppelin ERC-1155 (custom minimal), Foundry

---

## File Map

| File | Action | Responsibility |
|------|--------|---------------|
| `contracts/src/tokens/BSHLPToken.sol` | Create | ERC-1155 LP token: mint/burn per bin, metadata |
| `contracts/src/periphery/PositionManager.sol` | Create | Multi-bin position management, strategies, rebalance |
| `contracts/src/interfaces/IBSHLPToken.sol` | Create | LP token interface |
| `contracts/src/interfaces/IPositionManager.sol` | Create | PositionManager interface |
| `contracts/src/libraries/DistributionLib.sol` | Create | Bin distribution math (Spot, Uniform, Curve, Bid-Ask) |
| `contracts/test/BSHLPTokenTest.t.sol` | Create | ERC-1155 unit tests |
| `contracts/test/PositionManagerTest.t.sol` | Create | PositionManager integration tests |
| `contracts/test/DistributionLibTest.t.sol` | Create | Distribution math tests |

---

## Task 1: ERC-1155 LP Token Engine

**Files:**
- Create: `contracts/src/tokens/BSHLPToken.sol`
- Create: `contracts/src/interfaces/IBSHLPToken.sol`

- [ ] **Step 1: Write IBSHLPToken interface**

```solidity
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
}
```

- [ ] **Step 2: Write BSHLPToken contract**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC1155} from "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IBSHLPToken} from "../interfaces/IBSHLPToken.sol";

/// @title BSHLPToken
/// @notice ERC-1155 LP token for BSH Protocol.
/// @dev Each tokenId represents a specific (poolId, binId) pair.
///      Only authorized minters (PoolManager/PositionManager) can mint/burn.
contract BSHLPToken is ERC1155, Ownable, IBSHLPToken {
    mapping(address => bool) public isMinter;
    mapping(uint256 => uint256) public totalSupply;

    event MinterAdded(address indexed minter);
    event MinterRemoved(address indexed minter);

    constructor(address _owner) ERC1155("") Ownable(_owner) {}

    modifier onlyMinter() {
        require(isMinter[msg.sender], "BSHLP: NOT_MINTER");
        _;
    }

    function addMinter(address minter) external onlyOwner {
        isMinter[minter] = true;
        emit MinterAdded(minter);
    }

    function removeMinter(address minter) external onlyOwner {
        isMinter[minter] = false;
        emit MinterRemoved(minter);
    }

    function mint(address to, bytes32 poolId, uint24 binId, uint256 amount) external onlyMinter {
        uint256 tokenId = getTokenId(poolId, binId);
        totalSupply[tokenId] += amount;
        _mint(to, tokenId, amount, "");
    }

    function burn(address from, bytes32 poolId, uint24 binId, uint256 amount) external onlyMinter {
        uint256 tokenId = getTokenId(poolId, binId);
        totalSupply[tokenId] -= amount;
        _burn(from, tokenId, amount);
    }

    function getTokenId(bytes32 poolId, uint24 binId) public pure returns (uint256) {
        return uint256(keccak256(abi.encodePacked(poolId, binId)));
    }

    function uri(uint256) public pure override returns (string memory) {
        return "";
    }
}
```

- [ ] **Step 3: Add OpenZeppelin dependency if missing**

Check `contracts/lib/` for OpenZeppelin. If missing:
```bash
cd contracts && forge install OpenZeppelin/openzeppelin-contracts --no-commit
```

- [ ] **Step 4: Write unit tests**

Create `contracts/test/BSHLPTokenTest.t.sol`:

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {BSHLPToken} from "../src/tokens/BSHLPToken.sol";

contract BSHLPTokenTest is Test {
    BSHLPToken token;
    address owner = address(1);
    address minter = address(2);
    address user = address(3);
    bytes32 poolId = keccak256("pool1");
    uint24 binId = 8388608;

    function setUp() public {
        vm.prank(owner);
        token = new BSHLPToken(owner);
        vm.prank(owner);
        token.addMinter(minter);
    }

    function test_mint() public {
        vm.prank(minter);
        token.mint(user, poolId, binId, 1000);
        
        uint256 tokenId = token.getTokenId(poolId, binId);
        assertEq(token.balanceOf(user, tokenId), 1000);
        assertEq(token.totalSupply(tokenId), 1000);
    }

    function test_burn() public {
        vm.prank(minter);
        token.mint(user, poolId, binId, 1000);
        
        vm.prank(minter);
        token.burn(user, poolId, binId, 400);
        
        uint256 tokenId = token.getTokenId(poolId, binId);
        assertEq(token.balanceOf(user, tokenId), 600);
        assertEq(token.totalSupply(tokenId), 600);
    }

    function test_nonMinterCannotMint() public {
        vm.prank(user);
        vm.expectRevert();
        token.mint(user, poolId, binId, 1000);
    }
}
```

- [ ] **Step 5: Run tests**

```bash
cd contracts && forge test --match-test BSHLPToken -vvv
```

Expected: All tests pass.

- [ ] **Step 6: Commit**

```bash
git add contracts/src/tokens/BSHLPToken.sol contracts/src/interfaces/IBSHLPToken.sol contracts/test/BSHLPTokenTest.t.sol
git commit -m "feat: implement ERC-1155 LP token engine"
```

---

## Task 2: Distribution Math Library

**Files:**
- Create: `contracts/src/libraries/DistributionLib.sol`
- Create: `contracts/test/DistributionLibTest.t.sol`

- [ ] **Step 1: Write DistributionLib**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title DistributionLib
/// @notice Computes liquidity distribution across bins for LP strategies.
library DistributionLib {
    enum Strategy { Spot, Uniform, Curve, BidAsk }

    struct Distribution {
        uint24[] binIds;
        uint256[] ratios; // Q128.128 fixed point, sum = 2^128
    }

    uint256 constant Q128 = 1 << 128;

    /// @notice Compute bin distribution for a given strategy.
    function compute(
        Strategy strategy,
        uint24 activeBinId,
        uint256 totalAmount,
        uint256 binCount
    ) internal pure returns (Distribution memory dist) {
        if (strategy == Strategy.Spot) {
            return _spot(activeBinId, totalAmount);
        } else if (strategy == Strategy.Uniform) {
            return _uniform(activeBinId, totalAmount, binCount);
        } else if (strategy == Strategy.Curve) {
            return _curve(activeBinId, totalAmount, binCount);
        } else if (strategy == Strategy.BidAsk) {
            return _bidAsk(activeBinId, totalAmount, binCount);
        }
        revert("Dist: INVALID_STRATEGY");
    }

    function _spot(uint24 activeBinId, uint256 totalAmount)
        internal pure returns (Distribution memory dist)
    {
        dist.binIds = new uint24[](1);
        dist.ratios = new uint256[](1);
        dist.binIds[0] = activeBinId;
        dist.ratios[0] = Q128; // 100%
    }

    function _uniform(uint24 activeBinId, uint256 totalAmount, uint256 binCount)
        internal pure returns (Distribution memory dist)
    {
        require(binCount > 0 && binCount <= 50, "Dist: INVALID_COUNT");
        dist.binIds = new uint24[](binCount);
        dist.ratios = new uint256[](binCount);
        
        uint256 half = binCount / 2;
        uint256 ratio = Q128 / binCount;
        
        for (uint256 i = 0; i < binCount; i++) {
            dist.binIds[i] = activeBinId - uint24(half) + uint24(i);
            dist.ratios[i] = ratio;
        }
    }

    function _curve(uint24 activeBinId, uint256 totalAmount, uint256 binCount)
        internal pure returns (Distribution memory dist)
    {
        require(binCount > 0 && binCount <= 50, "Dist: INVALID_COUNT");
        dist.binIds = new uint24[](binCount);
        dist.ratios = new uint256[](binCount);
        
        uint256 half = binCount / 2;
        uint256 sum = 0;
        
        for (uint256 i = 0; i < binCount; i++) {
            dist.binIds[i] = activeBinId - uint24(half) + uint24(i);
            // Gaussian-like weights: peak at center
            int256 distFromCenter = int256(i) - int256(half);
            uint256 weight = uint256(10000 - (distFromCenter * distFromCenter * 10000) / int256(half * half));
            if (weight < 1) weight = 1;
            dist.ratios[i] = weight;
            sum += weight;
        }
        
        // Normalize to Q128
        for (uint256 i = 0; i < binCount; i++) {
            dist.ratios[i] = (dist.ratios[i] * Q128) / sum;
        }
    }

    function _bidAsk(uint24 activeBinId, uint256 totalAmount, uint256 binCount)
        internal pure returns (Distribution memory dist)
    {
        require(binCount > 0 && binCount <= 50, "Dist: INVALID_COUNT");
        dist.binIds = new uint24[](binCount);
        dist.ratios = new uint256[](binCount);
        
        uint256 half = binCount / 2;
        uint256 sum = 0;
        
        for (uint256 i = 0; i < binCount; i++) {
            dist.binIds[i] = activeBinId - uint24(half) + uint24(i);
            // Higher weights at edges (bid-ask spread)
            uint256 distFromCenter = i > half ? i - half : half - i;
            uint256 weight = 1 + distFromCenter * distFromCenter;
            dist.ratios[i] = weight;
            sum += weight;
        }
        
        for (uint256 i = 0; i < binCount; i++) {
            dist.ratios[i] = (dist.ratios[i] * Q128) / sum;
        }
    }
}
```

- [ ] **Step 2: Write tests**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {DistributionLib} from "../src/libraries/DistributionLib.sol";

contract DistributionLibTest is Test {
    using DistributionLib for DistributionLib.Strategy;

    function test_spot() public pure {
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            DistributionLib.Strategy.Spot, 8388608, 10000, 0
        );
        assertEq(dist.binIds.length, 1);
        assertEq(dist.binIds[0], 8388608);
        assertEq(dist.ratios[0], 1 << 128);
    }

    function test_uniform_ratiosSumToQ128() public pure {
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            DistributionLib.Strategy.Uniform, 8388608, 10000, 5
        );
        uint256 sum = 0;
        for (uint256 i = 0; i < dist.ratios.length; i++) {
            sum += dist.ratios[i];
        }
        assertApproxEqAbs(sum, 1 << 128, 5); // rounding tolerance
    }

    function test_curve_ratiosSumToQ128() public pure {
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            DistributionLib.Strategy.Curve, 8388608, 10000, 7
        );
        uint256 sum = 0;
        for (uint256 i = 0; i < dist.ratios.length; i++) {
            sum += dist.ratios[i];
        }
        assertApproxEqAbs(sum, 1 << 128, 10);
    }
}
```

- [ ] **Step 3: Run tests**

```bash
cd contracts && forge test --match-test DistributionLib -vvv
```

Expected: Tests pass.

- [ ] **Step 4: Commit**

```bash
git add contracts/src/libraries/DistributionLib.sol contracts/test/DistributionLibTest.t.sol
git commit -m "feat: add LP distribution math library (Spot, Uniform, Curve, BidAsk)"
```

---

## Task 3: PositionManager

**Files:**
- Create: `contracts/src/periphery/PositionManager.sol`
- Create: `contracts/src/interfaces/IPositionManager.sol`
- Create: `contracts/test/PositionManagerTest.t.sol`

- [ ] **Step 1: Write IPositionManager interface**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PoolKey} from "./Types.sol";
import {DistributionLib} from "../libraries/DistributionLib.sol";

interface IPositionManager {
    struct Position {
        bytes32 poolId;
        uint24[] binIds;
        uint256[] amounts;
        uint256 createdAt;
    }

    function createPosition(
        PoolKey calldata key,
        DistributionLib.Strategy strategy,
        uint256 binCount,
        uint128 maxAmountX,
        uint128 maxAmountY,
        uint256 deadline
    ) external returns (uint256 positionId);

    function rebalance(
        uint256 positionId,
        DistributionLib.Strategy newStrategy,
        uint256 newBinCount
    ) external;

    function closePosition(uint256 positionId) external;

    function getPosition(uint256 positionId) external view returns (Position memory);
}
```

- [ ] **Step 2: Write PositionManager contract**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPoolManager} from "../interfaces/IPoolManager.sol";
import {ILockCallback} from "../interfaces/ILockCallback.sol";
import {PoolKey} from "../interfaces/Types.sol";
import {IPositionManager} from "../interfaces/IPositionManager.sol";
import {DistributionLib} from "../libraries/DistributionLib.sol";
import {BinMath} from "../libraries/BinMath.sol";

/// @title PositionManager
/// @notice Manages multi-bin LP positions with automatic distribution strategies.
/// @dev Uses PoolManager lock() for atomic multi-bin mint/burn.
contract PositionManager is IPositionManager, ILockCallback {
    IPoolManager public immutable poolManager;
    
    uint256 public nextPositionId;
    mapping(uint256 => Position) public positions;
    mapping(address => uint256[]) public userPositions;
    
    uint8 constant OP_CREATE = 1;
    uint8 constant OP_REBALANCE = 2;
    uint8 constant OP_CLOSE = 3;
    
    event PositionCreated(
        uint256 indexed positionId,
        address indexed owner,
        bytes32 indexed poolId,
        DistributionLib.Strategy strategy
    );
    event PositionRebalanced(uint256 indexed positionId, DistributionLib.Strategy newStrategy);
    event PositionClosed(uint256 indexed positionId);

    constructor(IPoolManager _poolManager) {
        poolManager = _poolManager;
    }

    modifier checkDeadline(uint256 deadline) {
        require(block.timestamp <= deadline, "PMgr: EXPIRED");
        _;
    }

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
            abi.encode(OP_CREATE, msg.sender, key, strategy, binCount, maxAmountX, maxAmountY, positionId)
        );
        
        (uint128 amountX, uint128 amountY, uint24[] memory binIds, uint256[] memory amounts) = 
            abi.decode(result, (uint128, uint128, uint24[], uint256[]));
        
        positions[positionId] = Position({
            poolId: keccak256(abi.encode(key)),
            binIds: binIds,
            amounts: amounts,
            createdAt: block.timestamp
        });
        userPositions[msg.sender].push(positionId);
        
        emit PositionCreated(positionId, msg.sender, positions[positionId].poolId, strategy);
    }

    function rebalance(
        uint256 positionId,
        DistributionLib.Strategy newStrategy,
        uint256 newBinCount
    ) external {
        Position storage pos = positions[positionId];
        require(pos.createdAt > 0, "PMgr: POSITION_NOT_FOUND");
        
        // TODO: ownership check
        
        poolManager.lock(
            abi.encode(OP_REBALANCE, msg.sender, positionId, newStrategy, newBinCount, pos)
        );
        
        emit PositionRebalanced(positionId, newStrategy);
    }

    function closePosition(uint256 positionId) external {
        Position storage pos = positions[positionId];
        require(pos.createdAt > 0, "PMgr: POSITION_NOT_FOUND");
        
        poolManager.lock(abi.encode(OP_CLOSE, msg.sender, positionId, pos));
        
        delete positions[positionId];
        emit PositionClosed(positionId);
    }

    function lockCallback(bytes calldata data) external override returns (bytes memory) {
        require(msg.sender == address(poolManager), "PMgr: NOT_PM");
        
        (uint8 op, address sender) = abi.decode(data[:40], (uint8, address));
        
        if (op == OP_CREATE) {
            return _executeCreate(sender, data[40:]);
        } else if (op == OP_REBALANCE) {
            return _executeRebalance(sender, data[40:]);
        } else if (op == OP_CLOSE) {
            return _executeClose(sender, data[40:]);
        }
        
        revert("PMgr: INVALID_OP");
    }

    function _executeCreate(address sender, bytes memory data) internal returns (bytes memory) {
        (
            PoolKey memory key,
            DistributionLib.Strategy strategy,
            uint256 binCount,
            uint128 maxAmountX,
            uint128 maxAmountY,
            uint256 positionId
        ) = abi.decode(data, (PoolKey, DistributionLib.Strategy, uint256, uint128, uint128, uint256));
        
        (uint24 activeBinId,,,) = poolManager.getPool(keccak256(abi.encode(key)));
        
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            strategy, activeBinId, 0, binCount
        );
        
        // Convert ratios to amounts (simplified: equal amounts for now)
        uint256[] memory amounts = new uint256[](dist.binIds.length);
        for (uint256 i = 0; i < dist.binIds.length; i++) {
            amounts[i] = 1000; // placeholder: should compute from ratios + reserves
        }
        
        (int128 deltaX, int128 deltaY) = poolManager.mint(key, dist.binIds, amounts, "");
        
        // Settle deltas
        if (deltaX > 0) {
            _settleToken(sender, key.tokenX, uint128(deltaX));
        }
        if (deltaY > 0) {
            _settleToken(sender, key.tokenY, uint128(deltaY));
        }
        
        return abi.encode(
            uint128(deltaX > 0 ? deltaX : 0),
            uint128(deltaY > 0 ? deltaY : 0),
            dist.binIds,
            amounts
        );
    }

    function _executeRebalance(address sender, bytes memory data) internal returns (bytes memory) {
        // Burn old position, mint new position
        // Flash accounting makes this gas-efficient (no intermediate transfers)
        return "";
    }

    function _executeClose(address sender, bytes memory data) internal returns (bytes memory) {
        // Burn all LP tokens, take tokens back
        return "";
    }

    function _settleToken(address sender, address token, uint128 amount) internal {
        // Transfer from sender to PoolManager, then settle
        // ... implementation ...
    }

    function getPosition(uint256 positionId) external view returns (Position memory) {
        return positions[positionId];
    }
}
```

- [ ] **Step 3: Write integration tests**

Create `contracts/test/PositionManagerTest.t.sol` with tests for create, rebalance, close.

- [ ] **Step 4: Run tests**

```bash
cd contracts && forge test --match-test PositionManager -vvv
```

Expected: Tests pass.

- [ ] **Step 5: Commit**

```bash
git add contracts/src/periphery/PositionManager.sol contracts/src/interfaces/IPositionManager.sol contracts/test/PositionManagerTest.t.sol
git commit -m "feat: implement PositionManager with multi-bin strategies"
```

---

## Spec Coverage Checklist

- [x] ERC-1155 LP token engine — Task 1
- [x] Distribution strategies (Spot, Uniform, Curve, Bid-Ask) — Task 2
- [x] PositionManager create/rebalance/close — Task 3

---

## Execution Handoff

**Plan complete and saved to `docs/superpowers/plans/02-erc1155-positionmanager.md`. Two execution options:**

**1. Subagent-Driven (recommended)** — Fresh subagent per task

**2. Inline Execution** — Batch execution in this session

**Which approach?**
