use crate::bin_math::BIN_OFFSET;
use crate::graph::{PoolEdge, PoolGraph, TokenNode};
use ethers::types::Address;
use std::sync::Arc;

/// Pool data synchronizer.
pub struct PoolSyncer {
    graph: Arc<PoolGraph>,
}

impl PoolSyncer {
    pub fn new(graph: Arc<PoolGraph>) -> Self {
        Self { graph }
    }

    /// Sync pool data from blockchain.
    pub async fn sync_pools(&self) -> Result<(), String> {
        // This would fetch from RPC/Subgraph in real implementation
        // For now, add some mock pools for testing
        self.add_mock_pools();
        Ok(())
    }

    /// Add mock pools for testing.
    fn add_mock_pools(&self) {
        // Mock WETH token
        let weth = TokenNode::native(Address::from_low_u64_be(1), "WETH".to_string(), 18);

        // Mock USDC token
        let usdc = TokenNode::new(Address::from_low_u64_be(2), "USDC".to_string(), 6);

        // Mock bin-based pool (WETH/USDC)
        let pool = PoolEdge::new(
            [1u8; 32],
            weth.address,
            usdc.address,
            10,         // 0.10% bin step
            BIN_OFFSET, // active bin at parity
            30,         // 0.30% base fee
            1_000_000_000_000_000_000u128,
        );

        self.graph.upsert_pool(pool, weth, usdc);
    }
}
