# Rust Router Fixes & Blockchain Integration — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the price impact calculation bug, add blockchain data sync via ethers-rs, and ensure the Rust router compiles and passes all tests.

**Architecture:** The router is an Axum HTTP service with a petgraph-based pool graph. We fix the price impact formula, add a blockchain sync module that listens to pool events and updates the graph, and improve the Quoter to use bitmap lookup instead of linear scan.

**Tech Stack:** Rust, Axum, petgraph, ethers-rs, tokio, DashMap, LRU

---

## File Map

| File | Action | Responsibility |
|------|--------|---------------|
| `router/routing-engine/src/pathfinder.rs` | Modify | Fix price impact formula |
| `router/routing-engine/src/quoter.rs` | Modify | Add bitmap-based bin lookup |
| `router/routing-engine/src/sync.rs` | Create | Blockchain event sync module |
| `router/routing-engine/src/lib.rs` | Modify | Export sync module |
| `router/routing-engine/src/main.rs` | Modify | Start sync task |
| `router/routing-engine/tests/pathfinder_tests.rs` | Modify | Add price impact tests |
| `router/Cargo.toml` | Modify | Add ethers-rs dependency |

---

## Task 1: Fix Price Impact Calculation

**Files:**
- Modify: `router/routing-engine/src/pathfinder.rs`
- Modify: `router/routing-engine/tests/pathfinder_tests.rs`

- [ ] **Step 1: Locate the buggy function**

Find `calculate_price_impact` in `pathfinder.rs`. The current implementation:
```rust
fn calculate_price_impact(amount_in: U256, amount_out: U256) -> f64 {
    let impact = (amount_in.as_u128() as f64 / amount_out.as_u128() as f64 - 1.0) * 100.0;
    impact.abs()
}
```

- [ ] **Step 2: Replace with correct formula**

```rust
/// Calculate price impact as a percentage.
/// Correct formula: (1 - spot_price / execution_price) * 100
/// Where:
///   spot_price = reserve_out / reserve_in (for the route)
///   execution_price = amount_out / amount_in
///
/// For single-hop: uses pool reserves directly.
/// For multi-hop: uses the overall amounts.
fn calculate_price_impact(
    amount_in: U256,
    amount_out: U256,
    spot_price: f64, // Theoretical spot price (output/input at current reserves)
) -> f64 {
    if amount_in.is_zero() || amount_out.is_zero() {
        return 0.0;
    }
    
    let execution_price = amount_out.as_u128() as f64 / amount_in.as_u128() as f64;
    
    if spot_price <= 0.0 || execution_price <= 0.0 {
        return 0.0;
    }
    
    let impact = (1.0 - execution_price / spot_price) * 100.0;
    impact.max(0.0)
}
```

- [ ] **Step 3: Update callers to pass spot_price**

Find all call sites of `calculate_price_impact` and pass the pool's spot price. For a single pool:
```rust
let spot_price = pool.reserve_y.as_u128() as f64 / pool.reserve_x.as_u128() as f64;
let impact = calculate_price_impact(amount_in, amount_out, spot_price);
```

- [ ] **Step 4: Write failing test for the old formula**

```rust
#[test]
fn test_price_impact_old_formula_is_wrong() {
    // Different decimal tokens: USDC (6) vs ETH (18)
    // amount_in = 1000 USDC = 1000 * 10^6
    // amount_out = 0.5 ETH = 0.5 * 10^18
    // Old formula: (1000e6 / 0.5e18 - 1) * 100 → nonsensical
    
    let amount_in = U256::from(1_000_000_000u64); // 1000 USDC
    let amount_out = U256::from(500_000_000_000_000_000u64); // 0.5 ETH
    let spot_price = 2000.0; // 1 ETH = 2000 USDC
    
    // New formula: execution_price = 0.5 ETH / 1000 USDC = 0.0005 ETH/USDC
    // spot_price = 1/2000 = 0.0005 ETH/USDC
    // impact should be ~0% for this exact match
    let impact = calculate_price_impact(amount_in, amount_out, spot_price);
    assert!((impact - 0.0).abs() < 0.1, "Expected ~0% impact, got {}%", impact);
}

#[test]
fn test_price_impact_with_slippage() {
    let amount_in = U256::from(10_000_000_000u64); // 10000 USDC
    let amount_out = U256::from(4_950_000_000_000_000_000u64); // ~4.95 ETH (0.1% slippage)
    let spot_price = 2000.0;
    
    let impact = calculate_price_impact(amount_in, amount_out, spot_price);
    // Should be around 1% (price moved against the trader)
    assert!(impact > 0.0 && impact < 5.0, "Expected small positive impact, got {}%", impact);
}
```

- [ ] **Step 5: Run tests**

```bash
cd router && cargo test price_impact -- --nocapture
```

Expected: Tests pass.

- [ ] **Step 6: Commit**

```bash
git add router/routing-engine/src/pathfinder.rs router/routing-engine/tests/
git commit -m "fix: correct price impact formula in router"
```

---

## Task 2: Add Blockchain Sync Module

**Files:**
- Modify: `router/Cargo.toml`
- Create: `router/routing-engine/src/sync.rs`
- Modify: `router/routing-engine/src/lib.rs`
- Modify: `router/routing-engine/src/main.rs`

- [ ] **Step 1: Add ethers-rs dependency**

Add to `router/Cargo.toml`:
```toml
[dependencies]
# ... existing deps ...
ether = { version = "2.0", features = ["rustls", "ws"] }
tokio = { version = "1", features = ["full"] }
```

- [ ] **Step 2: Create sync module**

```rust
// router/routing-engine/src/sync.rs
use ethers::{
    prelude::*,
    providers::{Provider, StreamExt, Ws},
};
use std::sync::Arc;
use tokio::sync::RwLock;

use crate::pool_graph::{PoolGraph, PoolEdge, TokenNode};

/// Configuration for blockchain sync.
pub struct SyncConfig {
    pub ws_url: String,
    pub pool_manager_address: Address,
    pub start_block: u64,
}

/// Syncs pool data from the blockchain into the PoolGraph.
pub struct BlockchainSync {
    config: SyncConfig,
    graph: Arc<RwLock<PoolGraph>>,
}

impl BlockchainSync {
    pub fn new(config: SyncConfig, graph: Arc<RwLock<PoolGraph>>) -> Self {
        Self { config, graph }
    }

    pub async fn start(&self) -> Result<(), Box<dyn std::error::Error>> {
        let provider = Provider::<Ws>::connect(&self.config.ws_url).await?;
        let provider = Arc::new(provider);

        // Listen for Swap, Mint, Burn events from PoolManager
        // This is a simplified version — real implementation needs ABI decoding
        
        let filter = Filter::new()
            .address(self.config.pool_manager_address)
            .from_block(self.config.start_block);

        let mut stream = provider.subscribe_logs(&filter).await?;

        while let Some(log) = stream.next().await {
            self.process_log(log).await?;
        }

        Ok(())
    }

    async fn process_log(&self, log: Log) -> Result<(), Box<dyn std::error::Error>> {
        // Decode log and update graph
        // For now, just log it
        tracing::info!("Received log: {:?}", log);
        Ok(())
    }
}
```

- [ ] **Step 3: Export sync module**

Add to `router/routing-engine/src/lib.rs`:
```rust
pub mod sync;
```

- [ ] **Step 4: Start sync in main**

```rust
// In router/routing-engine/src/main.rs
use routing_engine::sync::{BlockchainSync, SyncConfig};

#[tokio::main]
async fn main() {
    // ... existing setup ...
    
    let graph = Arc::new(RwLock::new(pool_graph));
    
    // Start blockchain sync in background
    let sync_config = SyncConfig {
        ws_url: std::env::var("WS_URL").unwrap_or_else(|_| "ws://localhost:8545".to_string()),
        pool_manager_address: "0x...".parse().unwrap(),
        start_block: 0,
    };
    
    let sync = BlockchainSync::new(sync_config, graph.clone());
    tokio::spawn(async move {
        if let Err(e) = sync.start().await {
            tracing::error!("Sync error: {}", e);
        }
    });
    
    // ... existing axum server setup ...
}
```

- [ ] **Step 5: Run compilation check**

```bash
cd router && cargo check
```

Expected: Compiles successfully.

- [ ] **Step 6: Commit**

```bash
git add router/
git commit -m "feat: add blockchain event sync module to router"
```

---

## Task 3: Quoter Bitmap Lookup

**Files:**
- Modify: `router/routing-engine/src/quoter.rs`

- [ ] **Step 1: Add bitmap-based bin advancement**

The current `_advance_bin` uses linear scan. Replace with a bitmap-aware approach:

```rust
/// Find the next bin with liquidity using bitmap data.
/// This should query the pool's bitmap state.
fn find_next_bin_with_liquidity(
    &self,
    pool_id: &str,
    current_bin: u32,
    direction: bool, // true = up, false = down
) -> Option<u32> {
    // In a real implementation, this would query the BinBitmap contract
    // For now, use the pool graph's stored bitmap info
    
    if let Some(pool) = self.graph.get_pool(pool_id) {
        if direction {
            // Search forward
            pool.bitmap.find_next_set(current_bin + 1)
        } else {
            // Search backward
            pool.bitmap.find_prev_set(current_bin.saturating_sub(1))
        }
    } else {
        None
    }
}
```

- [ ] **Step 2: Update quote_swap to use bitmap**

Replace the linear scan in `quote_swap` with bitmap lookups.

- [ ] **Step 3: Add bitmap data structure**

```rust
/// Simplified 3-level bitmap representation.
pub struct BinBitmap {
    level2: u64,
    level1: [u64; 64],
    level0: [u64; 4096],
}

impl BinBitmap {
    pub fn find_next_set(&self, start_bin: u32) -> Option<u32> {
        // Level 0 search
        let word_idx = (start_bin / 64) as usize;
        let bit_idx = (start_bin % 64) as u32;
        
        if word_idx < self.level0.len() {
            let word = self.level0[word_idx] >> bit_idx;
            if word != 0 {
                return Some(start_bin + word.trailing_zeros());
            }
        }
        
        // Level 1 and 2 search would continue here...
        // Simplified for plan — full implementation in code
        None
    }
}
```

- [ ] **Step 4: Run tests**

```bash
cd router && cargo test
```

Expected: All tests pass.

- [ ] **Step 5: Commit**

```bash
git add router/routing-engine/src/quoter.rs
git commit -m "perf: replace linear scan with bitmap lookup in quoter"
```

---

## Spec Coverage Checklist

- [x] Price impact formula fix — Task 1
- [x] Blockchain sync module — Task 2
- [x] Quoter bitmap lookup — Task 3

---

## Execution Handoff

**Plan complete and saved to `docs/superpowers/plans/04-rust-router-fixes.md`. Two execution options:**

**1. Subagent-Driven (recommended)** — Fresh subagent per task

**2. Inline Execution** — Batch execution in this session

**Which approach?**
