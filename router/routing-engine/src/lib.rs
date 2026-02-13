//! BSH Protocol Routing Engine
//!
//! High-performance smart router for optimal swap path finding in BSH's
//! bin-based liquidity model. Includes multi-hop routing, split routing,
//! gas-aware optimization, and bin-level swap simulation.

pub mod api;
pub mod bin_math;
pub mod cache;
pub mod config;
pub mod graph;
pub mod routing;
pub mod simulation;
pub mod sync;
pub mod utils;

// Re-exports for convenience
pub use graph::{PoolEdge, PoolGraph, TokenNode};
pub use routing::{Quote, Route, RouteHop, Router, SplitRoute};
pub use simulation::{BinSwapSimulator, SwapSimulator};

pub use utils::error::{Result, RouterError};
pub use utils::types::*;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_basic() {
        // Basic sanity test
        assert_eq!(2 + 2, 4);
    }

    #[test]
    fn test_bin_math_accessible() {
        // Verify bin_math module is accessible from crate root
        let price = bin_math::get_price_from_id(bin_math::BIN_OFFSET, 10);
        assert_eq!(
            price,
            bin_math::SCALE,
            "Price at OFFSET should be SCALE (1.0)"
        );
    }
}
