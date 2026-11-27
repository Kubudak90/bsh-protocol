# BSH Protocol Deployment Guide

## Prerequisites

- [Foundry](https://book.getfoundry.sh/) installed
- `PRIVATE_KEY` environment variable set
- RPC endpoint for target network

## Local Deployment (Anvil)

```bash
cd contracts
anvil --fork-url $MAINNET_RPC

# In another terminal
forge script script/Deploy.s.sol --rpc-url http://localhost:8545 --broadcast
```

## Sepolia Testnet Deployment

```bash
cd contracts
export PRIVATE_KEY=0x...
export SEPOLIA_RPC=https://sepolia.infura.io/v3/YOUR_KEY
export WETH_ADDRESS=0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9

forge script script/DeploySepolia.s.sol \
  --rpc-url $SEPOLIA_RPC \
  --broadcast \
  --verify \
  --etherscan-api-key $ETHERSCAN_API_KEY
```

## Deployment Checklist

- [ ] PoolManager deployed and verified
- [ ] HookRegistry deployed and linked to PoolManager
- [ ] Router deployed with correct WETH address
- [ ] Quoter deployed
- [ ] BSHLPToken deployed with minters authorized
- [ ] PositionManager deployed
- [ ] Governance address set correctly
- [ ] Test pool initialized and seeded with liquidity
- [ ] Swap test passed
- [ ] Mint/burn test passed

## Contract Addresses (Sepolia)

| Contract | Address |
|----------|---------|
| PoolManager | TBD |
| HookRegistry | TBD |
| Router | TBD |
| Quoter | TBD |
| BSHLPToken | TBD |
| PositionManager | TBD |

## Post-Deployment

1. Transfer governance to multisig
2. Set protocol fee (if applicable)
3. Register and approve Tier 2-3 hooks via HookRegistry
4. Seed initial pools with liquidity
5. Run integration tests against deployed contracts
