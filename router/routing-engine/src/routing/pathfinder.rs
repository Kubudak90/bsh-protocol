use crate::graph::{PoolEdge, PoolGraph};
use crate::routing::{Route, RouteHop};
use crate::simulation::BinSwapSimulator;
use crate::utils::{Result, RouterError, MAX_HOPS};
use ethers::types::{Address, U256};
use std::cmp::Ordering;
use std::collections::{BinaryHeap, HashMap};

#[derive(Clone)]
struct PathState {
    token: Address,
    amount_out: U256,
    path: Vec<PoolEdge>,
    gas_used: u64,
}

impl Eq for PathState {}

impl PartialEq for PathState {
    fn eq(&self, other: &Self) -> bool {
        self.amount_out == other.amount_out
    }
}

impl Ord for PathState {
    fn cmp(&self, other: &Self) -> Ordering {
        // Maximize output (reverse ordering for max-heap behavior)
        self.amount_out.cmp(&other.amount_out)
    }
}

impl PartialOrd for PathState {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

/// Find the best route between two tokens.
pub fn find_best_route(
    graph: &PoolGraph,
    token_in: Address,
    token_out: Address,
    amount_in: U256,
    max_hops: usize,
) -> Result<Route> {
    let max_hops = max_hops.min(MAX_HOPS);

    if !graph.has_path(token_in, token_out) {
        return Err(RouterError::NoRouteFound {
            from: token_in,
            to: token_out,
        });
    }

    let mut heap = BinaryHeap::new();
    let mut best: HashMap<Address, U256> = HashMap::new();

    // Start state
    heap.push(PathState {
        token: token_in,
        amount_out: amount_in,
        path: vec![],
        gas_used: 0,
    });

    while let Some(state) = heap.pop() {
        // Found destination
        if state.token == token_out {
            return build_route(state, amount_in);
        }

        // Skip if we've seen better
        if let Some(&best_amount) = best.get(&state.token) {
            if state.amount_out <= best_amount {
                continue;
            }
        }
        best.insert(state.token, state.amount_out);

        // Max hops reached
        if state.path.len() >= max_hops {
            continue;
        }

        // Explore neighbors
        for pool in graph.get_pools_for_token(state.token) {
            if let Some(next_token) = pool.other_token(state.token) {
                let amount_out = simulate_simple_swap(&pool, state.token, state.amount_out);

                let mut new_path = state.path.clone();
                new_path.push(pool.clone());

                heap.push(PathState {
                    token: next_token,
                    amount_out,
                    path: new_path,
                    gas_used: state.gas_used + estimate_gas(&pool),
                });
            }
        }
    }

    Err(RouterError::NoRouteFound {
        from: token_in,
        to: token_out,
    })
}

/// Simple swap simulation using bin-based math.
fn simulate_simple_swap(pool: &PoolEdge, token_in: Address, amount_in: U256) -> U256 {
    let swap_for_y = match pool.swap_for_y(token_in) {
        Some(dir) => dir,
        None => return U256::zero(),
    };

    match BinSwapSimulator::simulate_swap(pool, amount_in, swap_for_y) {
        Ok(result) => result.amount_out,
        Err(_) => {
            // Fallback: simple fee deduction
            let fee_bps = pool.effective_fee_bps();
            let fee_multiplier = U256::from(10_000 - fee_bps);
            let fee_divisor = U256::from(10_000);
            amount_in * fee_multiplier / fee_divisor
        }
    }
}

/// Estimate gas for a swap through a pool.
fn estimate_gas(pool: &PoolEdge) -> u64 {
    let mut gas = 80_000u64;

    if pool.has_hook() {
        gas += 50_000;
    }

    gas
}

/// Build a Route from the final path state.
fn build_route(state: PathState, initial_amount: U256) -> Result<Route> {
    let mut hops = Vec::new();
    let mut current_amount = initial_amount;
    let mut current_token = state.path.first().map(|p| p.token_x).unwrap_or_default();

    for pool in &state.path {
        let token_in = current_token;
        let token_out = pool.other_token(token_in).unwrap();
        let amount_out = simulate_simple_swap(pool, token_in, current_amount);

        hops.push(RouteHop::new(
            pool.clone(),
            token_in,
            token_out,
            current_amount,
            amount_out,
        ));

        current_amount = amount_out;
        current_token = token_out;
    }

    let spot_price = state.path.first().map(|p| p.spot_price()).unwrap_or(0.0);
    let price_impact = calculate_price_impact(initial_amount, state.amount_out, spot_price);

    Ok(Route::new(
        hops,
        initial_amount,
        state.amount_out,
        price_impact,
        state.gas_used,
    ))
}

/// Calculate price impact as a percentage.
/// Correct formula: (1 - execution_price / spot_price) * 100
/// Where:
///   spot_price = reserve_out / reserve_in (for the route)
///   execution_price = amount_out / amount_in
fn calculate_price_impact(amount_in: U256, amount_out: U256, spot_price: f64) -> f64 {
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bin_math::BIN_OFFSET;

    #[test]
    fn test_simple_swap_simulation() {
        let pool = PoolEdge::new(
            [0u8; 32],
            Address::from_low_u64_be(1),
            Address::from_low_u64_be(2),
            10,         // bin step
            BIN_OFFSET, // active bin
            30,         // 0.30% fee
            1_000_000_000_000_000_000_000u128,
        );

        let amount_in = U256::from(1_000_000u64);
        let amount_out = simulate_simple_swap(&pool, pool.token_x, amount_in);

        // Should have fee deducted
        assert!(amount_out < amount_in);
        assert!(amount_out > U256::zero());
    }

    #[test]
    fn test_price_impact_exact_match() {
        // amount_in = 1000 USDC, amount_out = 0.5 ETH
        // spot_price = 0.0005 ETH/USDC (1 ETH = 2000 USDC)
        // execution_price = 0.5 / 1000 = 0.0005
        // impact = (1 - 0.0005/0.0005) * 100 = 0%
        let amount_in = U256::from(1_000u64);
        let amount_out = U256::from(500_000u64); // scaled
        let spot_price = 500.0; // scaled to match
        let impact = calculate_price_impact(amount_in, amount_out, spot_price);
        assert!((impact - 0.0).abs() < 0.1, "Expected ~0% impact, got {}%", impact);
    }

    #[test]
    fn test_price_impact_with_slippage() {
        // amount_in = 10000, amount_out = ~4.95 (0.1% slippage)
        let amount_in = U256::from(10_000u64);
        let amount_out = U256::from(4_950u64);
        let spot_price = 0.5; // theoretical price
        let impact = calculate_price_impact(amount_in, amount_out, spot_price);
        // Should be positive
        assert!(impact > 0.0 && impact < 5.0, "Expected small positive impact, got {}%", impact);
    }

    #[test]
    fn test_price_impact_zero_input() {
        let impact = calculate_price_impact(U256::zero(), U256::from(100u64), 1.0);
        assert_eq!(impact, 0.0);
    }

    #[test]
    fn test_price_impact_zero_spot_price() {
        let impact = calculate_price_impact(U256::from(100u64), U256::from(50u64), 0.0);
        assert_eq!(impact, 0.0);
    }
}
