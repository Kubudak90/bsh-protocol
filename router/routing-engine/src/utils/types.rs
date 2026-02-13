/// Fixed-point Q96 constant for price calculations
pub const Q96: u128 = 1u128 << 96;

/// Maximum number of hops allowed in a route
pub const MAX_HOPS: usize = 4;

/// Maximum number of splits allowed
pub const MAX_SPLITS: usize = 3;

/// Minimum liquidity threshold (1 token)
pub const MIN_LIQUIDITY: u128 = 1_000_000_000_000_000_000;

/// Common addresses
pub mod addresses {
    use ethers::types::Address;
    use std::str::FromStr;

    /// WETH on Base
    pub fn weth() -> Address {
        Address::from_str("0x4200000000000000000000000000000000000006").unwrap()
    }

    /// USDC on Base
    pub fn usdc() -> Address {
        Address::from_str("0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913").unwrap()
    }
}

/// Helper functions for U256
pub mod u256_ext {
    use ethers::types::U256;

    pub fn to_f64(value: U256) -> f64 {
        let mut result = 0.0;
        let mut multiplier = 1.0;

        for word in value.0.iter() {
            result += (*word as f64) * multiplier;
            multiplier *= 2.0_f64.powi(64);
        }

        result
    }

    pub fn from_f64(value: f64) -> U256 {
        U256::from(value as u128)
    }
}
