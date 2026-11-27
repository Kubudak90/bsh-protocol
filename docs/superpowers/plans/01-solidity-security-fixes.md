# Solidity Security & Quality Fixes — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix critical security gaps (delta override limits, HookRegistry integration, gas limits) and upgrade code quality (custom errors, native ETH support) across all Solidity contracts.

**Architecture:** Add defense-in-depth to PoolManager hook callbacks, wire HookRegistry into initialization, cap unbounded loops in LimitOrderHook, and replace all string-based `require` with Solidity custom errors + NatSpec. Add WETH/ETH support to Router.

**Tech Stack:** Solidity 0.8.24, Foundry, OpenZeppelin (SafeERC20), EIP-1153 transient storage

---

## File Map

| File | Action | Responsibility |
|------|--------|---------------|
| `contracts/src/core/PoolManager.sol` | Modify | Add delta override limits, HookRegistry check, custom errors |
| `contracts/src/hooks/HookRegistry.sol` | Modify | Add `isApproved()` view function if missing |
| `contracts/src/hooks/IHook.sol` | Modify | Add custom error interface (already exists as interface) |
| `contracts/src/hooks/examples/LimitOrderHook.sol` | Modify | Cap `_fillOrdersAtBin` with `maxOrdersPerCross` |
| `contracts/src/periphery/Router.sol` | Modify | Add custom errors, WETH/ETH support, SafeERC20 |
| `contracts/src/periphery/Quoter.sol` | Modify | Add custom errors |
| `contracts/src/libraries/SafeERC20.sol` | Create | Minimal SafeERC20 for non-standard tokens |
| `contracts/test/PoolManagerTest.t.sol` | Modify | Add tests for delta limit, registry check |
| `contracts/test/LimitOrderHookTest.t.sol` | Modify | Add gas limit test |
| `contracts/test/RouterTest.t.sol` | Modify | Add ETH/WETH test |

---

## Task 1: Custom Errors — Foundation

**Files:**
- Create: `contracts/src/interfaces/Errors.sol`
- Modify: `contracts/src/core/PoolManager.sol:79-95` (modifiers)
- Modify: `contracts/src/periphery/Router.sol:83-87` (modifier)

- [ ] **Step 1: Write the custom errors file**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Errors
/// @notice Shared custom errors for all BSH Protocol contracts.
/// @dev Replacing string-based require() with these reduces gas and improves debugging.
error NotLocked();
error AlreadyLocked();
error Paused();
error NotGovernance();
error ZeroAddress();
error InvalidBaseFee();
error PoolAlreadyInitialized();
error PoolNotInitialized();
error PoolNotFound();
error ZeroAmount();
error ZeroOutput();
error InvalidHookReturn();
error SwapRejectedByHook();
error MintRejectedByHook();
error BurnRejectedByHook();
error DeltaOverrideNotAllowed();
error DeltaOverrideExceeded();
error HookDepthExceeded();
error NothingToSettle();
error NothingToTake();
error TakeExceedsDelta();
error ZeroRecipient();
error TransferFailed();
error ProtocolFeeTooHigh();
error AlreadyPaused();
error NotPaused();
error NoFeesToCollect();
error InvalidArrays();
error Expired();
error EmptyPath();
error PathMismatch();
error InsufficientOutput();
error ExcessiveX();
error ExcessiveY();
error InsufficientX();
error InsufficientY();
error InvalidOp();
error TransferFromFailed();
error HookNotApproved();
error Tier0NoDynamicFee();
error Tier0NoBeforeSwap();
error Tier0NoBeforeMint();
error Tier0NoBeforeBurn();
error Tier0NoReturnDelta();
error Tier1NoBeforeSwap();
error Tier1NoBeforeMint();
error Tier1NoBeforeBurn();
error Tier1NoReturnDelta();
error Tier2NoReturnDelta();
error OrdersPerCrossExceeded();
```

- [ ] **Step 2: Modify PoolManager modifiers to use custom errors**

Replace the four modifiers in `PoolManager.sol`:

```solidity
modifier onlyDuringLock() {
    if (currentLocker == address(0)) revert NotLocked();
    _;
}

modifier notPaused() {
    if (paused) revert Paused();
    _;
}

modifier onlyGovernance() {
    if (msg.sender != governance) revert NotGovernance();
    _;
}
```

- [ ] **Step 3: Modify Router modifier to use custom errors**

```solidity
modifier checkDeadline(uint256 deadline) {
    if (block.timestamp > deadline) revert Expired();
    _;
}
```

- [ ] **Step 4: Import Errors.sol in PoolManager and Router**

Add to top of each file:
```solidity
import {Errors} from "../interfaces/Errors.sol";
```

- [ ] **Step 5: Run compilation to verify custom errors compile**

```bash
cd contracts && forge build
```

Expected: Compilation succeeds with no new errors.

- [ ] **Step 6: Commit**

```bash
git add contracts/src/interfaces/Errors.sol contracts/src/core/PoolManager.sol contracts/src/periphery/Router.sol
git commit -m "feat: add shared custom errors foundation"
```

---

## Task 2: Delta Override Limit in PoolManager

**Files:**
- Modify: `contracts/src/core/PoolManager.sol:68` (add constant)
- Modify: `contracts/src/core/PoolManager.sol:447-456` (add limit check)

- [ ] **Step 1: Add MAX_DELTA_RATIO constant**

Add below line 68 (`MAX_PROTOCOL_FEE`):
```solidity
uint24 constant MAX_DELTA_RATIO_BPS = 1000; // 10% = 1000 basis points
```

- [ ] **Step 2: Add delta override limit check in `_afterSwapHook`**

Replace lines 447-456 (the `if (deltaOverride != 0)` block):

```solidity
if (deltaOverride != 0) {
    if (!HookFlags.hasAfterSwapReturnDelta(key.hook)) revert DeltaOverrideNotAllowed();

    // Enforce |deltaOverride| <= amountOut * MAX_DELTA_RATIO (10%)
    uint256 maxOverride = (uint256(amountOut) * MAX_DELTA_RATIO_BPS) / 10_000;
    if (uint256(deltaOverride > 0 ? deltaOverride : -deltaOverride) > maxOverride) {
        revert DeltaOverrideExceeded();
    }

    if (swapForY) {
        FlashAccounting.updateDelta(key.tokenY, int256(deltaOverride));
        deltaY += deltaOverride;
    } else {
        FlashAccounting.updateDelta(key.tokenX, int256(deltaOverride));
        deltaX += deltaOverride;
    }
}
```

- [ ] **Step 3: Write failing test for delta limit**

Add to `contracts/test/PoolManagerTest.t.sol`:

```solidity
function test_deltaOverride_exceedsLimit_reverts() public {
    // Setup: create pool with a Tier 3 hook that returns excessive delta override
    // ... setup code using existing test patterns ...
    
    // Expect revert with DeltaOverrideExceeded
    vm.expectRevert(abi.encodeWithSelector(DeltaOverrideExceeded.selector));
    
    // Execute swap that triggers the hook
    // ... swap call ...
}
```

- [ ] **Step 4: Run test**

```bash
cd contracts && forge test --match-test test_deltaOverride -vvv
```

Expected: Test passes (revert captured).

- [ ] **Step 5: Commit**

```bash
git add contracts/src/core/PoolManager.sol contracts/test/PoolManagerTest.t.sol
git commit -m "security: add 10% delta override limit for Tier 3 hooks"
```

---

## Task 3: HookRegistry Integration

**Files:**
- Modify: `contracts/src/core/PoolManager.sol:106-120` (initialize function)
- Create/Modify: `contracts/src/hooks/HookRegistry.sol` (add isApproved)

- [ ] **Step 1: Add HookRegistry interface import**

Add to PoolManager.sol imports:
```solidity
import {IHookRegistry} from "../interfaces/IHookRegistry.sol";
```

- [ ] **Step 2: Add HookRegistry state variable**

Add after line 53 (`globalProtocolFee`):
```solidity
/// @notice The HookRegistry contract for Tier 2-3 hook governance.
IHookRegistry public hookRegistry;
```

- [ ] **Step 3: Add setHookRegistry governance function**

Add after `transferGovernance` (around line 359):

```solidity
/// @notice Set the HookRegistry address. Only callable by governance.
function setHookRegistry(IHookRegistry _registry) external onlyGovernance {
    if (address(_registry) == address(0)) revert ZeroAddress();
    hookRegistry = _registry;
}
```

- [ ] **Step 4: Add registry check in initialize**

In `initialize()`, after `HookFlags.validateFlags(key.hook)` (line 118-119), add:

```solidity
// Tier 2-3 hooks require registry approval
uint8 tier = HookFlags.getTier(key.hook);
if (tier >= 2) {
    if (address(hookRegistry) == address(0)) revert HookNotApproved();
    if (!hookRegistry.isApproved(key.hook)) revert HookNotApproved();
}
```

- [ ] **Step 5: Create IHookRegistry interface**

Create `contracts/src/interfaces/IHookRegistry.sol`:

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IHookRegistry
/// @notice Interface for the HookRegistry that governs Tier 2-3 hooks.
interface IHookRegistry {
    /// @notice Check if a hook is approved for Tier 2-3 usage.
    function isApproved(address hook) external view returns (bool);
}
```

- [ ] **Step 6: Ensure HookRegistry implements isApproved**

Check `contracts/src/hooks/HookRegistry.sol`. If `isApproved` exists, skip. If not, add:

```solidity
function isApproved(address hook) external view returns (bool) {
    return approvedHooks[hook];
}
```

- [ ] **Step 7: Write test for registry check**

Add to `contracts/test/PoolManagerTest.t.sol`:

```solidity
function test_initialize_tier2HookWithoutRegistry_reverts() public {
    // Mine a Tier 2 hook address
    address tier2Hook = address(uint160(0x2000)); // tier = 2
    
    vm.expectRevert(abi.encodeWithSelector(HookNotApproved.selector));
    poolManager.initialize(
        PoolKey({tokenX: tokenA, tokenY: tokenB, binStep: 10, hook: tier2Hook}),
        8388608, 30
    );
}
```

- [ ] **Step 8: Run test**

```bash
cd contracts && forge test --match-test test_initialize_tier2Hook -vvv
```

Expected: Test passes.

- [ ] **Step 9: Commit**

```bash
git add contracts/src/core/PoolManager.sol contracts/src/interfaces/IHookRegistry.sol contracts/src/hooks/HookRegistry.sol contracts/test/PoolManagerTest.t.sol
git commit -m "security: integrate HookRegistry for Tier 2-3 hook approval"
```

---

## Task 4: LimitOrderHook Gas Limit

**Files:**
- Modify: `contracts/src/hooks/examples/LimitOrderHook.sol`

- [ ] **Step 1: Add MAX_ORDERS_PER_CROSS constant**

Add near top of contract:
```solidity
uint256 constant MAX_ORDERS_PER_CROSS = 50;
```

- [ ] **Step 2: Cap iteration in `_fillOrdersAtBin`**

Find `_fillOrdersAtBin` function. Add counter and cap:

```solidity
function _fillOrdersAtBin(bytes32 poolId, uint24 binId) internal {
    uint256 orderCount = ordersAtBin[poolId][binId].length;
    uint256 maxFill = orderCount > MAX_ORDERS_PER_CROSS ? MAX_ORDERS_PER_CROSS : orderCount;
    
    for (uint256 i = 0; i < maxFill; i++) {
        // existing fill logic
    }
    
    // Emit event if orders were skipped
    if (orderCount > MAX_ORDERS_PER_CROSS) {
        emit OrdersSkipped(poolId, binId, orderCount - MAX_ORDERS_PER_CROSS);
    }
}
```

- [ ] **Step 3: Add OrdersSkipped event**

```solidity
event OrdersSkipped(bytes32 indexed poolId, uint24 indexed binId, uint256 skippedCount);
```

- [ ] **Step 4: Write test for gas limit**

Add to `contracts/test/LimitOrderHookTest.t.sol`:

```solidity
function test_fillOrdersAtBin_cappedAtMax() public {
    // Place 60 orders at a bin
    // ... setup ...
    
    // Trigger bin cross
    // ... swap that crosses the bin ...
    
    // Assert only 50 orders were filled
    // ... assertion ...
}
```

- [ ] **Step 5: Run test**

```bash
cd contracts && forge test --match-test test_fillOrdersAtBin -vvv
```

Expected: Test passes.

- [ ] **Step 6: Commit**

```bash
git add contracts/src/hooks/examples/LimitOrderHook.sol contracts/test/LimitOrderHookTest.t.sol
git commit -m "security: cap LimitOrderHook fills per bin cross at 50"
```

---

## Task 5: SafeERC20 for Non-Standard Tokens

**Files:**
- Create: `contracts/src/libraries/SafeERC20.sol`
- Modify: `contracts/src/core/PoolManager.sol:570-575` (_transferOut)
- Modify: `contracts/src/periphery/Router.sol:315-323` (_transferFrom)

- [ ] **Step 1: Create SafeERC20 library**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title SafeERC20
/// @notice Minimal SafeERC20 for non-standard tokens (e.g. USDT that returns nothing).
library SafeERC20 {
    function safeTransfer(address token, address to, uint256 amount) internal {
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSelector(0xa9059cbb, to, amount)
        );
        require(success, "SafeERC20: TRANSFER_FAILED");
        if (data.length > 0) {
            require(abi.decode(data, (bool)), "SafeERC20: TRANSFER_FALSE");
        }
    }

    function safeTransferFrom(address token, address from, address to, uint256 amount) internal {
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSelector(0x23b872dd, from, to, amount)
        );
        require(success, "SafeERC20: TRANSFER_FROM_FAILED");
        if (data.length > 0) {
            require(abi.decode(data, (bool)), "SafeERC20: TRANSFER_FROM_FALSE");
        }
    }
}
```

- [ ] **Step 2: Update PoolManager._transferOut**

Replace lines 570-575:
```solidity
function _transferOut(address token, address to, uint256 amount) internal {
    SafeERC20.safeTransfer(token, to, amount);
}
```

Add import:
```solidity
import {SafeERC20} from "../libraries/SafeERC20.sol";
```

- [ ] **Step 3: Update Router._transferFrom**

Replace lines 315-323:
```solidity
function _transferFrom(address from, address to, address token, uint256 amount) internal {
    SafeERC20.safeTransferFrom(token, from, to, amount);
}
```

Add import:
```solidity
import {SafeERC20} from "../libraries/SafeERC20.sol";
```

- [ ] **Step 4: Run full test suite**

```bash
cd contracts && forge test
```

Expected: All 192 tests pass.

- [ ] **Step 5: Commit**

```bash
git add contracts/src/libraries/SafeERC20.sol contracts/src/core/PoolManager.sol contracts/src/periphery/Router.sol
git commit -m "fix: use SafeERC20 for non-standard token compatibility (USDT)"
```

---

## Task 6: Replace All String Requires with Custom Errors

**Files:**
- Modify: `contracts/src/core/PoolManager.sol` (all remaining require strings)
- Modify: `contracts/src/periphery/Router.sol` (all remaining require strings)
- Modify: `contracts/src/hooks/HookFlags.sol` (all require strings)
- Modify: `contracts/src/periphery/Quoter.sol` (all require strings)
- Modify: `contracts/src/hooks/examples/LimitOrderHook.sol` (all require strings)
- Modify: `contracts/src/hooks/examples/SurgePricingHook.sol` (all require strings)

- [ ] **Step 1: Replace PoolManager string requires**

Systematically replace each `require(condition, "STRING")` with:
```solidity
if (!condition) revert CustomError();
```

Using already-defined errors in `Errors.sol`. Examples:
- `require(_governance != address(0), "PM: ZERO_GOVERNANCE")` → `if (_governance == address(0)) revert ZeroAddress();`
- `require(baseFee >= 1 && baseFee <= 10000, "PM: INVALID_BASE_FEE")` → `if (baseFee < 1 || baseFee > 10000) revert InvalidBaseFee();`
- `require(amountIn > 0, "PM: ZERO_AMOUNT")` → `if (amountIn == 0) revert ZeroAmount();`
- etc.

- [ ] **Step 2: Replace Router string requires**

Same pattern. Examples:
- `require(params.path.length > 0, "Router: EMPTY_PATH")` → `if (params.path.length == 0) revert EmptyPath();`
- `require(amountOut >= params.minAmountOut, "Router: INSUFFICIENT_OUTPUT")` → `if (amountOut < params.minAmountOut) revert InsufficientOutput();`

- [ ] **Step 3: Replace HookFlags string requires**

Examples:
- `require(!hasGetDynamicFee(hook), "HookFlags: T0_NO_DYNAMIC_FEE")` → `if (hasGetDynamicFee(hook)) revert Tier0NoDynamicFee();`

- [ ] **Step 4: Run full test suite**

```bash
cd contracts && forge test
```

Expected: All tests pass. May need to update test assertions that check revert strings.

- [ ] **Step 5: Commit**

```bash
git add contracts/src/
git commit -m "refactor: replace all string requires with custom errors"
```

---

## Task 7: Native ETH / WETH Support in Router

**Files:**
- Modify: `contracts/src/periphery/Router.sol`
- Create: `contracts/src/interfaces/IWETH.sol`

- [ ] **Step 1: Create IWETH interface**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IWETH {
    function deposit() external payable;
    function withdraw(uint256 amount) external;
    function transfer(address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}
```

- [ ] **Step 2: Add WETH state and constructor param**

Add to Router.sol:
```solidity
IWETH public immutable weth;

constructor(IPoolManager _poolManager, address _weth) {
    poolManager = _poolManager;
    weth = IWETH(_weth);
}
```

- [ ] **Step 3: Add ETH swap support**

Add helper to handle ETH input/output in `_executeSwap`:

```solidity
/// @dev Handle ETH wrapping/unwrapping for WETH pairs.
function _handleEthIn(address token, uint256 amount) internal {
    if (token == address(weth) && msg.value > 0) {
        weth.deposit{value: msg.value}();
    }
}

function _handleEthOut(address token, address to, uint256 amount) internal {
    if (token == address(weth)) {
        weth.withdraw(amount);
        (bool success, ) = to.call{value: amount}("");
        if (!success) revert TransferFailed();
    }
}
```

- [ ] **Step 4: Add receive() function**

```solidity
receive() external payable {
    // Only accept ETH from WETH contract
    require(msg.sender == address(weth), "Router: ETH_NOT_FROM_WETH");
}
```

- [ ] **Step 5: Update test suite for WETH**

Add WETH mock and ETH swap test to `RouterTest.t.sol`.

- [ ] **Step 6: Run tests**

```bash
cd contracts && forge test
```

Expected: All tests pass.

- [ ] **Step 7: Commit**

```bash
git add contracts/src/periphery/Router.sol contracts/src/interfaces/IWETH.sol contracts/test/RouterTest.t.sol
git commit -m "feat: add native ETH/WETH support to Router"
```

---

## Spec Coverage Checklist

- [x] Delta override limit (%10) — Task 2
- [x] HookRegistry integration for Tier 2-3 — Task 3
- [x] LimitOrderHook gas cap — Task 4
- [x] SafeERC20 for non-standard tokens — Task 5
- [x] Custom errors throughout — Task 6
- [x] Native ETH support — Task 7

---

## Execution Handoff

**Plan complete and saved to `docs/superpowers/plans/01-solidity-security-fixes.md`. Two execution options:**

**1. Subagent-Driven (recommended)** — I dispatch a fresh subagent per task, review between tasks, fast iteration

**2. Inline Execution** — Execute tasks in this session using executing-plans, batch execution with checkpoints

**Which approach?**
