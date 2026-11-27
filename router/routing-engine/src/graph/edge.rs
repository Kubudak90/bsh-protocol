use crate::bin_math::BinBitmap;
use ethers::types::Address;
use serde::{Deserialize, Serialize};

/// Represents a bin-based liquidity pool connecting two tokens.
///
/// BSH Protocol uses bin-based liquidity (Liquidity Book style) where each
/// bin represents a discrete price point. Liquidity within a single bin
/// provides zero-slippage swaps up to the bin's reserve limits.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PoolEdge {
    /// Unique pool identifier (keccak256 of PoolKey)
    pub pool_id: [u8; 32],

    /// Token X address (the "base" token)
    pub token_x: Address,

    /// Token Y address (the "quote" token)
    pub token_y: Address,

    /// Bin step in basis points (1-200). Defines price granularity.
    /// binStep=10 means 0.10% spacing between adjacent bins.
    pub bin_step: u16,

    /// Currently active bin ID. This is where the market price sits.
    pub active_bin_id: u32,

    /// Base fee in basis points (e.g., 30 = 0.30%)
    pub base_fee: u32,

    /// Protocol fee as a percentage of base fee (e.g., 10 = 10% of base fee goes to protocol)
    pub protocol_fee: u32,

    /// Approximate total liquidity across all bins (used for routing weight/scoring)
    pub total_liquidity: u128,

    /// Reserve of token X in the active bin (for spot price calculation)
    pub reserve_x: u128,

    /// Reserve of token Y in the active bin (for spot price calculation)
    pub reserve_y: u128,

    /// Bin bitmap for O(1) liquidity lookup (optional)
    #[serde(skip)]
    pub bitmap: Option<BinBitmap>,

    /// Hook contract address (Address::zero() if no hook)
    pub hook_address: Address,
}

impl PoolEdge {
    /// Create a new bin-based pool edge.
    pub fn new(
        pool_id: [u8; 32],
        token_x: Address,
        token_y: Address,
        bin_step: u16,
        active_bin_id: u32,
        base_fee: u32,
        total_liquidity: u128,
    ) -> Self {
        Self {
            pool_id,
            token_x,
            token_y,
            bin_step,
            active_bin_id,
            base_fee,
            protocol_fee: 0,
            total_liquidity,
            reserve_x: 0,
            reserve_y: 0,
            bitmap: None,
            hook_address: Address::zero(),
        }
    }

    /// Create a pool edge with hook and protocol fee.
    #[allow(clippy::too_many_arguments)]
    pub fn with_hook(
        pool_id: [u8; 32],
        token_x: Address,
        token_y: Address,
        bin_step: u16,
        active_bin_id: u32,
        base_fee: u32,
        protocol_fee: u32,
        total_liquidity: u128,
        hook_address: Address,
    ) -> Self {
        Self {
            pool_id,
            token_x,
            token_y,
            bin_step,
            active_bin_id,
            base_fee,
            protocol_fee,
            total_liquidity,
            reserve_x: 0,
            reserve_y: 0,
            bitmap: None,
            hook_address,
        }
    }

    /// Get the other token in the pair.
    pub fn other_token(&self, token: Address) -> Option<Address> {
        if token == self.token_x {
            Some(self.token_y)
        } else if token == self.token_y {
            Some(self.token_x)
        } else {
            None
        }
    }

    /// Check if this pool contains a token.
    pub fn contains_token(&self, token: Address) -> bool {
        self.token_x == token || self.token_y == token
    }

    /// Determine swap direction.
    ///
    /// Returns `true` if `token_in` is token_x (i.e., swapping X for Y),
    /// `false` if swapping Y for X.
    pub fn swap_for_y(&self, token_in: Address) -> Option<bool> {
        if token_in == self.token_x {
            Some(true) // X -> Y
        } else if token_in == self.token_y {
            Some(false) // Y -> X
        } else {
            None
        }
    }

    /// Get the effective fee in basis points (base fee only, protocol fee is taken from base fee).
    pub fn effective_fee_bps(&self) -> u32 {
        self.base_fee
    }

    /// Set reserves for this pool (builder pattern).
    pub fn with_reserves(mut self, reserve_x: u128, reserve_y: u128) -> Self {
        self.reserve_x = reserve_x;
        self.reserve_y = reserve_y;
        self
    }

    /// Set bitmap for this pool (builder pattern).
    pub fn with_bitmap(mut self, bitmap: BinBitmap) -> Self {
        self.bitmap = Some(bitmap);
        self
    }

    /// Calculate spot price as reserve_y / reserve_x.
    pub fn spot_price(&self) -> f64 {
        if self.reserve_x == 0 {
            return 0.0;
        }
        self.reserve_y as f64 / self.reserve_x as f64
    }

    /// Get the current market price at the active bin (128.128 fixed-point).
    pub fn active_price_fp(&self) -> ethers::types::U256 {
        crate::bin_math::get_price_from_id(self.active_bin_id, self.bin_step)
    }

    /// Get the current market price at the active bin as f64 (for display/API).
    pub fn active_price(&self) -> f64 {
        crate::bin_math::price_to_f64(self.active_price_fp())
    }

    /// Check if this pool has a hook attached.
    pub fn has_hook(&self) -> bool {
        self.hook_address != Address::zero()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bin_math::BIN_OFFSET;

    fn make_pool() -> PoolEdge {
        PoolEdge::new(
            [1u8; 32],
            Address::from_low_u64_be(100),
            Address::from_low_u64_be(200),
            10,         // 0.10% bin step
            BIN_OFFSET, // active bin at parity
            30,         // 0.30% base fee
            1_000_000_000_000_000_000_000u128,
        )
    }

    #[test]
    fn test_other_token() {
        let pool = make_pool();
        let tx = Address::from_low_u64_be(100);
        let ty = Address::from_low_u64_be(200);
        assert_eq!(pool.other_token(tx), Some(ty));
        assert_eq!(pool.other_token(ty), Some(tx));
        assert_eq!(pool.other_token(Address::from_low_u64_be(999)), None);
    }

    #[test]
    fn test_contains_token() {
        let pool = make_pool();
        assert!(pool.contains_token(Address::from_low_u64_be(100)));
        assert!(pool.contains_token(Address::from_low_u64_be(200)));
        assert!(!pool.contains_token(Address::from_low_u64_be(300)));
    }

    #[test]
    fn test_swap_for_y() {
        let pool = make_pool();
        let tx = Address::from_low_u64_be(100);
        let ty = Address::from_low_u64_be(200);
        assert_eq!(pool.swap_for_y(tx), Some(true));
        assert_eq!(pool.swap_for_y(ty), Some(false));
        assert_eq!(pool.swap_for_y(Address::from_low_u64_be(999)), None);
    }

    #[test]
    fn test_active_price_at_offset() {
        let pool = make_pool();
        let price = pool.active_price();
        assert!(
            (price - 1.0).abs() < 1e-10,
            "Active price at OFFSET should be 1.0, got {}",
            price
        );
    }

    #[test]
    fn test_effective_fee() {
        let pool = make_pool();
        assert_eq!(pool.effective_fee_bps(), 30);
    }

    #[test]
    fn test_has_hook() {
        let pool = make_pool();
        assert!(!pool.has_hook());

        let pool_with_hook = PoolEdge::with_hook(
            [2u8; 32],
            Address::from_low_u64_be(100),
            Address::from_low_u64_be(200),
            10,
            BIN_OFFSET,
            30,
            10,
            1_000_000u128,
            Address::from_low_u64_be(999),
        );
        assert!(pool_with_hook.has_hook());
    }
}
