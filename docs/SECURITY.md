# BSH Protocol Security Policy

## Overview

BSH Protocol is a Bin + Singleton + Hook AMM built on Solidity 0.8.24. This document outlines the security measures, audit status, and bug bounty program.

## Smart Contract Security

### Architecture Safeguards

| Feature | Description |
|---------|-------------|
| Singleton Architecture | All pools live in a single `PoolManager` — reduces attack surface |
| Flash Accounting | All token movements settle atomically within `lock()` — no partial state |
| Custom Errors | Gas-efficient reverts with descriptive error codes |
| Hook Registry | Tier 2-3 hooks require governance approval + timelock |
| Delta Override Limit | Tier 3 hooks capped at 10% delta override |
| SafeERC20 | Handles non-standard ERC20 tokens (e.g., USDT) |

### Known Risks

1. **Hook Risk**: Tier 3 hooks with `afterSwapReturnDelta` can manipulate swap output up to 10%.
2. **Governance Risk**: `setHookRegistry`, `setBaseFee`, `setProtocolFee` are governance-only.
3. **Reentrancy**: Mitigated by the lock mechanism + checks-effects-interactions pattern.

## Bug Bounty Program

### Scope

- `src/core/PoolManager.sol`
- `src/core/BinEngine.sol`
- `src/core/FlashAccounting.sol`
- `src/periphery/Router.sol`
- `src/periphery/PositionManager.sol`
- `src/hooks/HookRegistry.sol`
- `src/tokens/BSHLPToken.sol`

### Rewards

| Severity | Reward Range |
|----------|-------------|
| Critical | Up to $50,000 |
| High | Up to $20,000 |
| Medium | Up to $5,000 |
| Low | Up to $1,000 |

### Reporting

Send reports to: security@bshprotocol.xyz

Required:
- Detailed vulnerability description
- Proof of concept (forge test preferred)
- Suggested fix

## Audit Status

| Phase | Status | Date |
|-------|--------|------|
| Internal Review | Complete | 2026-04 |
| Slither Static Analysis | Complete | 2026-04 |
| External Audit | Pending | TBD |
| Immunefi Bug Bounty | Pending | TBD |

## Security Contacts

- **Emergency**: security@bshprotocol.xyz
- **Discord**: #security channel
