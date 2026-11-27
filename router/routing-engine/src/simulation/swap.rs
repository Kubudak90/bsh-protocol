use crate::bin_math::{self, SCALE};
use crate::graph::PoolEdge;
use crate::utils::Result;
use crate::utils::RouterError;
use ethers::types::U256;

/// Bin-based swap simulator for off-chain calculation.
///
/// Simulates swaps through BSH's bin-based liquidity model where each bin
/// offers zero-slippage trading at a discrete price, and the active bin
/// moves when a bin is depleted.
///
/// All price calculations now use **128.128 fixed-point** U256 arithmetic,
/// exactly matching the Solidity `BinMath.sol` library.
pub struct BinSwapSimulator;

impl BinSwapSimulator {
    pub fn new() -> Self {
        Self
    }

    /// Simulate a swap within a single bin (zero-slippage at the bin's price).
    ///
    /// Within the active bin:
    ///   X -> Y: amountOut = mulDiv(amountIn, price, SCALE)
    ///   Y -> X: amountOut = mulDiv(amountIn, SCALE, price)
    ///
    /// If the input amount exceeds the bin's opposite reserve, the bin is
    /// depleted and the remaining amount is returned in `amount_remaining`.
    ///
    /// # Arguments
    /// * `bin_id` - The bin to swap in.
    /// * `bin_step` - The pool's bin step.
    /// * `reserve_x` - Current X reserve in this bin.
    /// * `reserve_y` - Current Y reserve in this bin.
    /// * `amount_in` - Amount being swapped in.
    /// * `swap_for_y` - true = X -> Y, false = Y -> X.
    /// * `fee_bps` - Fee in basis points.
    pub fn simulate_single_bin_swap(
        bin_id: u32,
        bin_step: u16,
        reserve_x: u128,
        reserve_y: u128,
        amount_in: U256,
        swap_for_y: bool,
        fee_bps: u32,
    ) -> Result<BinSwapResult> {
        // Get the 128.128 fixed-point price for this bin
        let price = bin_math::get_price_from_id(bin_id, bin_step);

        // Calculate fee (all U256)
        let fee_amount = bin_math::calculate_fee(amount_in, fee_bps);
        let amount_in_after_fee = amount_in.saturating_sub(fee_amount);

        if swap_for_y {
            // X -> Y swap: output is in Y
            let max_output_y = U256::from(reserve_y);

            // How much X (after fee) is needed to drain all Y in this bin?
            // Y_out = mulDiv(x_in, price, SCALE)
            // To drain: reserve_y = mulDiv(x_needed, price, SCALE)
            // => x_needed = mulDiv(reserve_y, SCALE, price)
            if price.is_zero() {
                return Err(RouterError::SimulationError("Price is zero".to_string()));
            }
            let x_needed = bin_math::mul_div(max_output_y, SCALE, price);

            if amount_in_after_fee <= x_needed {
                // Bin has enough Y for the full swap
                let amount_out = bin_math::swap_within_bin(amount_in_after_fee, price, true);
                Ok(BinSwapResult {
                    amount_out,
                    amount_remaining: U256::zero(),
                    fee_amount,
                    bin_depleted: false,
                })
            } else {
                // Bin is depleted: we consume all Y
                let used_after_fee = x_needed;
                let used_gross = if fee_bps < 10_000 {
                    used_after_fee * U256::from(10_000u64) / U256::from((10_000 - fee_bps) as u64)
                } else {
                    U256::zero()
                };

                let actual_fee = used_gross.saturating_sub(used_after_fee);
                let remaining = amount_in.saturating_sub(used_gross);

                Ok(BinSwapResult {
                    amount_out: max_output_y,
                    amount_remaining: remaining,
                    fee_amount: actual_fee,
                    bin_depleted: true,
                })
            }
        } else {
            // Y -> X swap: output is in X
            let max_output_x = U256::from(reserve_x);

            // How much Y (after fee) is needed to drain all X in this bin?
            // X_out = mulDiv(y_in, SCALE, price)
            // To drain: reserve_x = mulDiv(y_needed, SCALE, price)
            // => y_needed = mulDiv(reserve_x, price, SCALE)
            let y_needed = bin_math::mul_div(max_output_x, price, SCALE);

            if amount_in_after_fee <= y_needed {
                // Bin has enough X for the full swap
                if price.is_zero() {
                    return Err(RouterError::SimulationError("Price is zero".to_string()));
                }
                let amount_out = bin_math::swap_within_bin(amount_in_after_fee, price, false);

                Ok(BinSwapResult {
                    amount_out,
                    amount_remaining: U256::zero(),
                    fee_amount,
                    bin_depleted: false,
                })
            } else {
                // Bin is depleted: we consume all X
                let used_after_fee = y_needed;
                let used_gross = if fee_bps < 10_000 {
                    used_after_fee * U256::from(10_000u64) / U256::from((10_000 - fee_bps) as u64)
                } else {
                    U256::zero()
                };

                let actual_fee = used_gross.saturating_sub(used_after_fee);
                let remaining = amount_in.saturating_sub(used_gross);

                Ok(BinSwapResult {
                    amount_out: max_output_x,
                    amount_remaining: remaining,
                    fee_amount: actual_fee,
                    bin_depleted: true,
                })
            }
        }
    }

    /// Simulate a full swap through a pool, traversing bins as needed.
    ///
    /// This is a simplified simulation that estimates the output based on
    /// the pool's total liquidity distributed around the active bin. In
    /// production, real bin reserve data from the chain/indexer would be used.
    ///
    /// # Arguments
    /// * `pool` - The pool to swap through.
    /// * `amount_in` - Total amount to swap.
    /// * `swap_for_y` - true = X -> Y, false = Y -> X.
    pub fn simulate_swap(pool: &PoolEdge, amount_in: U256, swap_for_y: bool) -> Result<SwapResult> {
        if pool.total_liquidity == 0 {
            return Err(RouterError::InsufficientLiquidity {
                required: amount_in.to_string(),
                available: "0".to_string(),
            });
        }

        if amount_in.is_zero() {
            return Ok(SwapResult {
                amount_out: U256::zero(),
                active_bin_after: pool.active_bin_id,
                bins_crossed: 0,
                total_fee: U256::zero(),
            });
        }

        let fee_bps = pool.effective_fee_bps();

        // Estimate how many bins we need to cross based on liquidity.
        let estimated_bins = 20u32;
        let liquidity_per_bin = pool.total_liquidity / estimated_bins as u128;

        if liquidity_per_bin == 0 {
            return Err(RouterError::InsufficientLiquidity {
                required: amount_in.to_string(),
                available: "0".to_string(),
            });
        }

        let mut remaining = amount_in;
        let mut total_out = U256::zero();
        let mut total_fee = U256::zero();
        let mut current_bin_id = pool.active_bin_id;
        let mut bins_crossed: u32 = 0;

        // Maximum bins to traverse (safety limit)
        let max_bins = 50u32;

        while !remaining.is_zero() && bins_crossed < max_bins {
            let price = bin_math::get_price_from_id(current_bin_id, pool.bin_step);

            // Estimate reserves for this bin
            let (reserve_x, reserve_y) =
                estimate_bin_reserves(liquidity_per_bin, price, current_bin_id, pool.active_bin_id);

            // Simulate swap in this bin
            let result = Self::simulate_single_bin_swap(
                current_bin_id,
                pool.bin_step,
                reserve_x,
                reserve_y,
                remaining,
                swap_for_y,
                fee_bps,
            )?;

            total_out += result.amount_out;
            total_fee += result.fee_amount;

            if result.bin_depleted {
                remaining = result.amount_remaining;
                bins_crossed += 1;

                // Move to next bin using bitmap if available, otherwise linear scan
                let next_bin = if let Some(ref bitmap) = pool.bitmap {
                    if swap_for_y {
                        // X -> Y: price decreases, search downward
                        bitmap.find_prev_set(current_bin_id.saturating_sub(1))
                    } else {
                        // Y -> X: price increases, search upward
                        bitmap.find_next_set(current_bin_id + 1)
                    }
                } else {
                    bin_math::next_bin_id(current_bin_id, swap_for_y)
                };

                match next_bin {
                    Some(next_id) => current_bin_id = next_id,
                    None => break, // Hit boundary
                }
            } else {
                remaining = U256::zero();
            }
        }

        if total_out.is_zero() {
            return Err(RouterError::InsufficientLiquidity {
                required: amount_in.to_string(),
                available: "0".to_string(),
            });
        }

        Ok(SwapResult {
            amount_out: total_out,
            active_bin_after: current_bin_id,
            bins_crossed,
            total_fee,
        })
    }
}

impl Default for BinSwapSimulator {
    fn default() -> Self {
        Self::new()
    }
}

/// Estimate bin reserves based on total liquidity and bin position.
///
/// In a real implementation, these would come from on-chain data. Here we
/// model a simplified distribution where the active bin has both X and Y,
/// bins above have only X, and bins below have only Y.
///
/// `price` is in 128.128 fixed-point format.
fn estimate_bin_reserves(
    liquidity_per_bin: u128,
    price: U256,
    bin_id: u32,
    active_bin_id: u32,
) -> (u128, u128) {
    if bin_id == active_bin_id {
        // Active bin has both reserves (split 50/50 by value)
        let value = liquidity_per_bin;
        let reserve_y = value / 2;
        // reserve_x = (value/2) / price = mulDiv(value/2, SCALE, price)
        let reserve_x = if !price.is_zero() {
            bin_math::mul_div(U256::from(value / 2), SCALE, price).as_u128()
        } else {
            value / 2
        };
        (reserve_x, reserve_y)
    } else if bin_id > active_bin_id {
        // Above active: only X token
        // reserve_x = liquidity_per_bin / price
        let reserve_x = if !price.is_zero() {
            bin_math::mul_div(U256::from(liquidity_per_bin), SCALE, price).as_u128()
        } else {
            liquidity_per_bin
        };
        (reserve_x, 0)
    } else {
        // Below active: only Y token
        (0, liquidity_per_bin)
    }
}

/// Result of simulating a swap within a single bin.
#[derive(Debug, Clone)]
pub struct BinSwapResult {
    /// Amount of output token received.
    pub amount_out: U256,

    /// Amount remaining if the bin was depleted.
    pub amount_remaining: U256,

    /// Fee amount charged.
    pub fee_amount: U256,

    /// Whether the bin was fully depleted.
    pub bin_depleted: bool,
}

/// Result of a full swap simulation (potentially crossing multiple bins).
#[derive(Debug, Clone)]
pub struct SwapResult {
    /// Total output amount.
    pub amount_out: U256,

    /// Active bin ID after the swap.
    pub active_bin_after: u32,

    /// Number of bins crossed during the swap.
    pub bins_crossed: u32,

    /// Total fee amount charged.
    pub total_fee: U256,
}

// Re-export the old name for backwards compat inside the crate
pub type SwapSimulator = BinSwapSimulator;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bin_math::BIN_OFFSET;

    // ─── Single-bin swap tests ──────────────────────────────────

    #[test]
    fn test_single_bin_x_for_y_no_depletion() {
        // Bin at parity (price=1.0), 30bps fee
        // fee = 10_000 * 30 / 10_000 = 30
        // amount_after_fee = 10_000 - 30 = 9_970
        // amount_out = mulDiv(9_970, SCALE, SCALE) = 9_970
        let result = BinSwapSimulator::simulate_single_bin_swap(
            BIN_OFFSET,
            10,
            1_000_000,
            1_000_000,
            U256::from(10_000u64),
            true,
            30,
        )
        .unwrap();

        assert!(!result.bin_depleted);
        assert_eq!(result.amount_remaining, U256::zero());
        assert!(result.amount_out > U256::zero());
        // Output should be less than input due to fee
        assert!(
            result.amount_out < U256::from(10_000u64),
            "Output {} should be less than input 10000 due to fees",
            result.amount_out
        );
        // Output should be 9970 (30bps fee on 10000)
        assert_eq!(result.amount_out, U256::from(9_970u64));
    }

    #[test]
    fn test_single_bin_y_for_x_no_depletion() {
        let result = BinSwapSimulator::simulate_single_bin_swap(
            BIN_OFFSET,
            10,
            1_000_000,
            1_000_000,
            U256::from(10_000u64),
            false,
            30,
        )
        .unwrap();

        assert!(!result.bin_depleted);
        assert!(result.amount_out > U256::zero());
        assert!(
            result.amount_out < U256::from(10_000u64),
            "Output {} should be less than input 10000 due to fees",
            result.amount_out
        );
        // Output should be 9970 (30bps fee on 10000, price=1.0)
        assert_eq!(result.amount_out, U256::from(9_970u64));
    }

    #[test]
    fn test_single_bin_depletion() {
        // Small reserve, large input => bin depleted
        let result = BinSwapSimulator::simulate_single_bin_swap(
            BIN_OFFSET,
            10,
            1000,
            50, // Only 50 Y available
            U256::from(1000u64),
            true,
            30,
        )
        .unwrap();

        assert!(result.bin_depleted);
        assert_eq!(result.amount_out, U256::from(50u64));
        assert!(result.amount_remaining > U256::zero());
    }

    #[test]
    fn test_single_bin_zero_input() {
        let result = BinSwapSimulator::simulate_single_bin_swap(
            BIN_OFFSET,
            10,
            1000,
            1000,
            U256::zero(),
            true,
            30,
        )
        .unwrap();

        assert_eq!(result.amount_out, U256::zero());
        assert!(!result.bin_depleted);
    }

    #[test]
    fn test_single_bin_zero_fee() {
        let result = BinSwapSimulator::simulate_single_bin_swap(
            BIN_OFFSET,
            10,
            1_000_000,
            1_000_000,
            U256::from(100u64),
            true,
            0, // No fee
        )
        .unwrap();

        // With price=1.0 and no fee, output should equal input
        assert_eq!(result.amount_out, U256::from(100u64));
        assert_eq!(result.fee_amount, U256::zero());
    }

    #[test]
    fn test_single_bin_high_price() {
        // Bin above parity: binId = OFFSET + 1000 with step=10 => price ~= 1.001^1000 ~= 2.716
        let bin_id = BIN_OFFSET + 1000;
        let price = bin_math::get_price_from_id(bin_id, 10);

        let result = BinSwapSimulator::simulate_single_bin_swap(
            bin_id,
            10,
            1_000_000,
            1_000_000,
            U256::from(100u64),
            true,
            0,
        )
        .unwrap();

        // X -> Y with high price: output should be > input
        // amount_out = mulDiv(100, price, SCALE)
        let expected_out = bin_math::swap_within_bin(U256::from(100u64), price, true);
        assert_eq!(result.amount_out, expected_out);
    }

    // ─── Full swap simulation tests ─────────────────────────────

    #[test]
    fn test_simulate_swap_basic() {
        let pool = PoolEdge::new(
            [1u8; 32],
            Address::from_low_u64_be(100),
            Address::from_low_u64_be(200),
            10,
            BIN_OFFSET,
            30,
            1_000_000_000_000_000_000_000u128,
        );

        let amount_in = U256::from(1_000_000_000_000_000_000u128); // 1 token

        let result = BinSwapSimulator::simulate_swap(&pool, amount_in, true).unwrap();

        assert!(result.amount_out > U256::zero());
        assert!(result.amount_out < amount_in); // Less due to fees
        assert!(result.total_fee > U256::zero());
    }

    #[test]
    fn test_simulate_swap_zero_liquidity() {
        let pool = PoolEdge::new(
            [1u8; 32],
            Address::from_low_u64_be(100),
            Address::from_low_u64_be(200),
            10,
            BIN_OFFSET,
            30,
            0u128, // No liquidity
        );

        let result = BinSwapSimulator::simulate_swap(&pool, U256::from(1000u64), true);
        assert!(result.is_err());
    }

    #[test]
    fn test_simulate_swap_zero_amount() {
        let pool = PoolEdge::new(
            [1u8; 32],
            Address::from_low_u64_be(100),
            Address::from_low_u64_be(200),
            10,
            BIN_OFFSET,
            30,
            1_000_000_000u128,
        );

        let result = BinSwapSimulator::simulate_swap(&pool, U256::zero(), true).unwrap();
        assert_eq!(result.amount_out, U256::zero());
        assert_eq!(result.bins_crossed, 0);
    }

    #[test]
    fn test_simulate_swap_y_for_x() {
        let pool = PoolEdge::new(
            [1u8; 32],
            Address::from_low_u64_be(100),
            Address::from_low_u64_be(200),
            10,
            BIN_OFFSET,
            30,
            1_000_000_000_000_000_000_000u128,
        );

        let amount_in = U256::from(1_000_000_000_000_000_000u128);
        let result = BinSwapSimulator::simulate_swap(&pool, amount_in, false).unwrap();

        assert!(result.amount_out > U256::zero());
    }

    #[test]
    fn test_simulate_swap_with_hook() {
        let pool = PoolEdge::with_hook(
            [1u8; 32],
            Address::from_low_u64_be(100),
            Address::from_low_u64_be(200),
            10,
            BIN_OFFSET,
            30,
            10,
            1_000_000_000_000_000_000_000u128,
            Address::from_low_u64_be(999),
        );

        let amount_in = U256::from(1_000_000_000_000_000_000u128);
        let result = BinSwapSimulator::simulate_swap(&pool, amount_in, true).unwrap();
        assert!(result.amount_out > U256::zero());
    }

    // ─── Estimate bin reserves tests ────────────────────────────

    #[test]
    fn test_estimate_reserves_active_bin() {
        let price = bin_math::get_price_from_id(BIN_OFFSET, 10); // SCALE = 1.0
        let (rx, ry) = estimate_bin_reserves(1000, price, BIN_OFFSET, BIN_OFFSET);
        assert!(rx > 0);
        assert!(ry > 0);
        assert_eq!(ry, 500); // 50% of 1000
    }

    #[test]
    fn test_estimate_reserves_above_active() {
        let price = bin_math::get_price_from_id(BIN_OFFSET + 1, 10);
        let (rx, ry) = estimate_bin_reserves(1000, price, BIN_OFFSET + 1, BIN_OFFSET);
        assert!(rx > 0);
        assert_eq!(ry, 0); // Only X above active
    }

    #[test]
    fn test_estimate_reserves_below_active() {
        let price = bin_math::get_price_from_id(BIN_OFFSET - 1, 10);
        let (rx, ry) = estimate_bin_reserves(1000, price, BIN_OFFSET - 1, BIN_OFFSET);
        assert_eq!(rx, 0); // Only Y below active
        assert!(ry > 0);
    }

    use ethers::types::Address;
}
