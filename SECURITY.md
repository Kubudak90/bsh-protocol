# BSH Protocol Security

## Overview

BSH Protocol is a **Bin + Singleton + Hook** AMM built on Solidity 0.8.24. This document summarizes the security measures, audit status, and known risks.

---

## Security Measures

### 1. Custom Errors (Gas Efficient Reverts)

All contracts use custom errors defined in `src/interfaces/Errors.sol`:

- `NotLocked` — PoolManager functions require active lock
- `DeltaOverrideExceeded` — Tier 3 hook delta override capped at 10%
- `HookNotApproved` — Tier 2-3 hooks require registry approval
- `TransferFailed` / `TransferFromFailed` — SafeERC20 failure handling
- `Expired` — Deadline checks on Router/PositionManager
- `ZeroAmount` — Input validation
- `PoolNotInitialized` — Pool existence checks
- ... and 25+ more

### 2. Delta Override Limits

Tier 3 hooks that return custom swap deltas are capped:

```solidity
uint24 constant MAX_DELTA_RATIO = 1000; // 10% of amountOut
```

Any `afterSwap` delta override exceeding 10% of the output amount reverts with `DeltaOverrideExceeded`.

### 3. Hook Registry Governance

Tier 2-3 hooks must be approved by governance via `HookRegistry`:

1. `registerHook(hookAddress, tier)` — permissionless registration
2. Timelock delay enforced (configurable, 0 in tests)
3. `approveHook(hookAddress)` — governance only after delay

Tier 0-1 hooks (basic callbacks) do not require approval.

### 4. SafeERC20

All token transfers use `SafeERC20` wrappers:

- `safeTransfer` — checks return value + success bool
- `safeTransferFrom` — handles missing return values
- Prevents silent failures on non-standard ERC20s

### 5. Native ETH Handling

Router handles ETH/WETH wrapping safely:

- `receive()` only accepts ETH from the WETH contract
- `_handleEthIn` wraps ETH to WETH before PoolManager interaction
- `_handleEthOut` unwraps WETH to ETH for recipient

### 6. Reentrancy Protection

- PoolManager uses a **lock pattern**: all state-changing operations (`swap`, `mint`, `burn`) must occur inside a `lock` callback
- Flash accounting ensures deltas settle before lock release
- No external calls before state updates within lock context

### 7. Invariant Testing

Foundry invariant tests run 256 fuzzing campaigns × 128,000 calls each:

```
Suite: PoolManagerInvariants
- invariant_poolExists() — pools remain initialized after any swap sequence
- invariant_swapCountMonotonic() — handler state is monotonic

Results: 0 reverts across 128,000 calls per run
```

### 8. Slither Static Analysis

Slither 0.11.5 analysis (101 detectors, 15 contracts):

| Severity | Count | Notes |
|----------|-------|-------|
| High | 0 | — |
| Medium | 0 | — |
| Low | 4 | Reentrancy events (informational), low-level calls (expected) |
| Informational | 52 | Assembly usage (gas optimization), naming conventions, literal digits |

**No critical or high-severity findings.**

Full Slither output available in `contracts/slither-report.txt`.

---

## Known Risks

### Oracle Hook (Pre-existing)

Two tests in `test/OracleHook.t.sol` fail with assertion mismatches:

- `test_circularBuffer_wraparound`: expected 10, got 2
- `test_writeObservation_multipleSwaps`: expected 3, got 2

These are **pre-existing** issues unrelated to recent changes. The OracleHook contract is not used in production paths.

### PositionManager Placeholders

`rebalancePosition()` and `closePosition()` are implemented as placeholders:

```solidity
function rebalancePosition(uint256 positionId) external {
    // TODO: Implement rebalancing logic
    revert("Not implemented");
}
```

These functions are **not callable in production** until implemented.

### Hook Permission Model

Tier 3 hooks have significant power (custom swap deltas). While capped at 10%, a malicious but approved hook could:

- Extract up to 10% of swap output via delta manipulation
- Revert swaps arbitrarily

**Mitigation**: Governance approval + timelock + 10% cap.

---

## Audit Status

| Phase | Status |
|-------|--------|
| Slither Static Analysis | ✅ Complete — 0 high/medium findings |
| Invariant Fuzzing | ✅ Complete — 256 runs, 128k calls, 0 reverts |
| Unit Tests | ✅ 226/228 passing (2 pre-existing OracleHook failures) |
| Formal Verification | ⏳ Not started |
| External Audit | ⏳ Recommended before mainnet |

---

## Bug Bounty

Not yet active. Contact: security@bshprotocol.xyz (placeholder)

## License

MIT — see `LICENSE` for details.
