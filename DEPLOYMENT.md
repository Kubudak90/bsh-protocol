# BSH Protocol Deployment Guide

## Prerequisites

- [Foundry](https://getfoundry.sh/) (`forge`, `cast`, `anvil`)
- RPC endpoint (e.g., Base Sepolia, Ethereum Sepolia)
- Private key with testnet ETH for gas

## Environment Setup

```bash
cd contracts
cp .env.example .env
```

Edit `.env`:

```bash
SEPOLIA_RPC=https://sepolia.base.org
PRIVATE_KEY=0x...
ETHERSCAN_API_KEY=...  # Optional for verification
```

## Deploy to Sepolia

```bash
source .env
forge script script/DeploySepolia.s.sol \
  --rpc-url $SEPOLIA_RPC \
  --private-key $PRIVATE_KEY \
  --broadcast \
  --verify \
  --etherscan-api-key $ETHERSCAN_API_KEY
```

## Deployed Contracts

The deployment script deploys in this order:

| # | Contract | Purpose |
|---|----------|---------|
| 1 | `MockWETH` | Wrapped ETH for testnet |
| 2 | `MockERC20` (USDC) | Test stablecoin |
| 3 | `MockERC20` (BSH) | Test governance token |
| 4 | `PoolManager` | Singleton pool manager |
| 5 | `Router` | User-facing swap/liquidity entry |
| 6 | `Quoter` | Off-chain swap simulation |
| 7 | `HookRegistry` | Hook governance registry |

## Post-Deployment Steps

### 1. Set HookRegistry on PoolManager

Already done in deployment script:

```solidity
poolManager.setHookRegistry(IHookRegistry(address(hookRegistry)));
```

### 2. Initialize Pools

Example: WETH/USDC pool with 50-bp fee tier and OracleHook:

```solidity
PoolKey memory key = PoolKey({
    token0: address(weth),
    token1: address(usdc),
    fee: 50,  // 0.5%
    binStep: 10,
    hook: address(oracleHook)
});

poolManager.initialize(key, startingPrice);
```

### 3. Approve Hooks (Tier 2-3)

For production hooks requiring Tier 2 or 3:

```solidity
// Register (permissionless)
hookRegistry.registerHook(hookAddress, 3);

// Wait for timelock (e.g., 2 days)

// Approve (governance only)
hookRegistry.approveHook(hookAddress);
```

### 4. Verify Contracts

If `--verify` failed during broadcast:

```bash
forge verify-contract \
  --chain-id 84532 \
  --watch \
  <DEPLOYED_ADDRESS> \
  src/core/PoolManager.sol:PoolManager
```

## Testnet Addresses (Base Sepolia)

| Contract | Address | Tx Hash |
|----------|---------|---------|
| PoolManager | `0xfB52c94A0d06D0273317acAD712382bE1D1C9a27` | `0xa12157815282d037a6e7d4723d2048a388ae336886d5393c23fee0fe4e90bf63` |
| Router | `0x077D6e13222BfE0d948F2a996731620e39197A88` | `0xf877492f509cd279fae7d6d76114a36b4e2ea269ce155f71277dc4e4de46f041` |
| Quoter | `0xC9ED4e38Ae187BA58253Cda59b530305c11dA170` | `0xd25434e350f3fa4e55f24449822fb1c470e8ed37a24b1dda231e89446dc4a7af` |
| HookRegistry | `0x8D56Cdc12e0E60694639e15E4d6721672b5C0222` | `0xfa0799535c6c8bf525a5f61fffc68049727e0461696a98add85fade6e5ee2d11` |
| BSHLPToken | `0x29EfE795Edc54ba23D0aaBFc99963666F0a1dF15` | `0x1e716aa98d1cb829f3e21852ea9799affac7b27b6d1e938a7733133573faf127` |
| PositionManager | `0xf47D25109dc564414a7D4211136358Fd9fA6Ebd8` | `0x2383c34d18bb4191b80cbb30d1868029b92f00b0b5db102eeb676f8e38fa3e0d` |

Block: `40643128` on Base Sepolia (chainId: `84532`)

## Frontend Integration

Update `frontend/src/config/contracts.ts` with deployed addresses:

```typescript
export const CONTRACTS = {
  poolManager: "0x...",
  router: "0x...",
  quoter: "0x...",
  hookRegistry: "0x...",
  weth: "0x...",
};
```

## Gas Benchmarks

From `.gas-snapshot` (latest run):

| Operation | Gas (avg) |
|-----------|-----------|
| `PoolManager.swap` | ~185,000 |
| `PoolManager.mint` | ~210,000 |
| `PoolManager.burn` | ~140,000 |
| `Router.swap` | ~220,000 |
| `Router.addLiquidity` | ~260,000 |
| `PositionManager.createPosition` | ~320,000 |
| `HookRegistry.registerHook` | ~55,000 |
| `HookRegistry.approveHook` | ~35,000 |

See `contracts/.gas-snapshot` for full details.

## Troubleshooting

### Stack Too Deep

If compilation fails with "Stack too deep":

```toml
# foundry.toml
[profile.default]
via_ir = true
```

Already enabled for `PositionManager.sol`.

### Verification Failures

Ensure optimizer settings match:

```toml
[profile.default.optimizer]
enabled = true
runs = 200
```

## Mainnet Considerations

Before mainnet deployment:

1. **External audit** — recommended for all core contracts
2. **Bug bounty** — launch Immunefi or similar program
3. **Timelock** — set HookRegistry timelock to 2-7 days
4. **Multisig** — use Gnosis Safe for governance
5. **Monitoring** — set up Tenderly/Hexagate alerts

## Resources

- [Foundry Book](https://book.getfoundry.sh/)
- [Base Sepolia Faucet](https://www.coinbase.com/faucets/base-sepolia-faucet)
- [BSH Protocol Spec](bsh-protocol-spec.md)
