use crate::graph::{PoolEdge, PoolGraph};
use crate::routing::{Route, RouteHop};
use crate::simulation::BinSwapSimulator;
use crate::utils::{Result, RouterError};
use ethers::types::{Address, U256};

/// Find the best single-hop route between two tokens.
///
/// Evaluates all available pools connecting the two tokens and selects
/// the one producing the highest output after fees and bin traversal.
pub fn find_best_single_hop_route(
    graph: &PoolGraph,
    token_in: Address,
    token_out: Address,
    amount_in: U256,
) -> Result<Route> {
    let pools_from_in = graph.get_pools_for_token(token_in);

    let mut best_route: Option<Route> = None;
    let mut best_output = U256::zero();

    for pool in pools_from_in {
        if let Some(other_token) = pool.other_token(token_in) {
            if other_token == token_out {
                match simulate_swap_through_pool(&pool, token_in, token_out, amount_in) {
                    Ok((amount_out, gas_estimate, _bins_crossed)) => {
                        if amount_out > best_output {
                            best_output = amount_out;

                            let price_impact =
                                calculate_price_impact(&pool, token_in, amount_in, amount_out);

                            let hop = RouteHop::new(
                                pool.clone(),
                                token_in,
                                token_out,
                                amount_in,
                                amount_out,
                            );

                            best_route = Some(Route::new(
                                vec![hop],
                                amount_in,
                                amount_out,
                                price_impact,
                                gas_estimate,
                            ));
                        }
                    }
                    Err(_) => continue,
                }
            }
        }
    }

    best_route.ok_or(RouterError::NoRouteFound {
        from: token_in,
        to: token_out,
    })
}

/// Simulate a swap through a specific pool using bin-based simulation.
fn simulate_swap_through_pool(
    pool: &PoolEdge,
    token_in: Address,
    _token_out: Address,
    amount_in: U256,
) -> Result<(U256, u64, u32)> {
    let swap_for_y = pool
        .swap_for_y(token_in)
        .ok_or_else(|| RouterError::InternalError("Token not in pool".to_string()))?;

    let result = BinSwapSimulator::simulate_swap(pool, amount_in, swap_for_y)?;

    let gas_estimate = estimate_swap_gas(pool, result.bins_crossed);

    Ok((result.amount_out, gas_estimate, result.bins_crossed))
}

/// Estimate gas for a bin-based swap.
///
/// Gas model:
/// - Base cost: 80_000 gas per swap
/// - Additional bin crossing: 20_000 gas per bin crossed
/// - Hook overhead: 50_000 gas if a hook is attached
fn estimate_swap_gas(pool: &PoolEdge, bins_crossed: u32) -> u64 {
    let mut gas = 80_000u64; // Base cost per swap

    // Additional gas for each bin crossed beyond the first
    if bins_crossed > 0 {
        gas += bins_crossed as u64 * 20_000;
    }

    // Hook overhead
    if pool.has_hook() {
        gas += 50_000;
    }

    gas
}

/// Calculate price impact using bin prices.
///
/// Compares the executed rate against the bin's market price to determine
/// how much the trade moved the price.
fn calculate_price_impact(
    pool: &PoolEdge,
    token_in: Address,
    amount_in: U256,
    amount_out: U256,
) -> f64 {
    if amount_in.is_zero() || amount_out.is_zero() {
        return 0.0;
    }

    let market_price = pool.active_price();
    if market_price <= 0.0 {
        return 0.0;
    }

    let in_f64 = amount_in.as_u128() as f64;
    let out_f64 = amount_out.as_u128() as f64;

    let swap_for_y = pool.swap_for_y(token_in).unwrap_or(true);

    // Actual execution rate
    let execution_rate = if swap_for_y {
        // X -> Y: rate = out / in (should be close to market_price)
        out_f64 / in_f64
    } else {
        // Y -> X: rate = in / out (should be close to market_price)
        in_f64 / out_f64
    };

    // Price impact = |1 - execution_rate / market_price| * 100
    let impact = (1.0 - execution_rate / market_price).abs() * 100.0;
    impact.min(100.0) // Cap at 100%
}

/// Find all possible single-hop routes and return them sorted by output.
pub fn find_all_single_hop_routes(
    graph: &PoolGraph,
    token_in: Address,
    token_out: Address,
    amount_in: U256,
) -> Vec<Route> {
    let pools_from_in = graph.get_pools_for_token(token_in);

    let mut routes = Vec::new();

    for pool in pools_from_in {
        if let Some(other_token) = pool.other_token(token_in) {
            if other_token == token_out {
                if let Ok((amount_out, gas_estimate, _bins_crossed)) =
                    simulate_swap_through_pool(&pool, token_in, token_out, amount_in)
                {
                    let price_impact =
                        calculate_price_impact(&pool, token_in, amount_in, amount_out);

                    let hop =
                        RouteHop::new(pool.clone(), token_in, token_out, amount_in, amount_out);

                    routes.push(Route::new(
                        vec![hop],
                        amount_in,
                        amount_out,
                        price_impact,
                        gas_estimate,
                    ));
                }
            }
        }
    }

    // Sort by output amount (descending)
    routes.sort_by(|a, b| b.total_amount_out.cmp(&a.total_amount_out));

    routes
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bin_math::BIN_OFFSET;
    use crate::graph::TokenNode;

    fn create_test_pool(
        token_x: Address,
        token_y: Address,
        base_fee: u32,
        total_liquidity: u128,
    ) -> PoolEdge {
        PoolEdge::new(
            [1u8; 32],
            token_x,
            token_y,
            10,         // 0.10% bin step
            BIN_OFFSET, // active bin at parity
            base_fee,
            total_liquidity,
        )
    }

    #[test]
    fn test_single_hop_routing() {
        let graph = PoolGraph::new();

        let token_a = Address::from_low_u64_be(100);
        let token_b = Address::from_low_u64_be(200);

        let token_a_node = TokenNode::new(token_a, "TOKEN_A".to_string(), 18);
        let token_b_node = TokenNode::new(token_b, "TOKEN_B".to_string(), 18);

        let pool = create_test_pool(
            token_a,
            token_b,
            30, // 0.30% fee
            1_000_000_000_000_000_000_000u128,
        );

        graph.upsert_pool(pool, token_a_node, token_b_node);

        let amount_in = U256::from(1_000_000_000_000_000_000u128); // 1 token
        let route = find_best_single_hop_route(&graph, token_a, token_b, amount_in);

        assert!(route.is_ok());
        let route = route.unwrap();

        assert_eq!(route.hops.len(), 1);
        assert!(route.total_amount_out > U256::zero());
        assert!(route.total_amount_out < amount_in); // Less due to fees
        assert!(route.price_impact >= 0.0);
        assert!(route.gas_estimate > 0);
    }

    #[test]
    fn test_no_direct_pool() {
        let graph = PoolGraph::new();

        let token_a = Address::from_low_u64_be(100);
        let token_b = Address::from_low_u64_be(200);

        let amount_in = U256::from(1_000_000_000_000_000_000u128);
        let result = find_best_single_hop_route(&graph, token_a, token_b, amount_in);

        assert!(result.is_err());
        match result {
            Err(RouterError::NoRouteFound { .. }) => (),
            _ => panic!("Expected NoRouteFound error"),
        }
    }

    #[test]
    fn test_multiple_pools_same_pair() {
        let graph = PoolGraph::new();

        let token_a = Address::from_low_u64_be(100);
        let token_b = Address::from_low_u64_be(200);

        let token_a_node = TokenNode::new(token_a, "TOKEN_A".to_string(), 18);
        let token_b_node = TokenNode::new(token_b, "TOKEN_B".to_string(), 18);

        // Pool 1: low fee, decent liquidity
        let pool1 = PoolEdge::new(
            [1u8; 32],
            token_a,
            token_b,
            5, // 0.05% bin step
            BIN_OFFSET,
            5, // 0.05% fee
            1_000_000_000_000_000_000_000u128,
        );

        // Pool 2: higher fee, more liquidity
        let pool2 = PoolEdge::new(
            [2u8; 32],
            token_a,
            token_b,
            25, // 0.25% bin step
            BIN_OFFSET,
            30, // 0.30% fee
            2_000_000_000_000_000_000_000u128,
        );

        graph.upsert_pool(pool1, token_a_node.clone(), token_b_node.clone());
        graph.upsert_pool(pool2, token_a_node, token_b_node);

        let amount_in = U256::from(1_000_000_000_000_000_000u128);
        let routes = find_all_single_hop_routes(&graph, token_a, token_b, amount_in);

        assert!(!routes.is_empty());

        // Best route should be first
        if routes.len() > 1 {
            assert!(routes[0].total_amount_out >= routes[1].total_amount_out);
        }
    }

    #[test]
    fn test_calculate_price_impact_basic() {
        let pool = create_test_pool(
            Address::from_low_u64_be(1),
            Address::from_low_u64_be(2),
            30,
            1_000_000_000u128,
        );

        let amount_in = U256::from(1_000_000u64);
        let amount_out = U256::from(997_000u64); // ~0.3% fee loss

        let impact = calculate_price_impact(&pool, pool.token_x, amount_in, amount_out);

        // Should be small impact
        assert!(impact < 5.0);
        assert!(impact >= 0.0);
    }

    #[test]
    fn test_insufficient_liquidity() {
        let pool = create_test_pool(
            Address::from_low_u64_be(1),
            Address::from_low_u64_be(2),
            30,
            0, // No liquidity
        );

        let result = BinSwapSimulator::simulate_swap(&pool, U256::from(1000u64), true);
        assert!(result.is_err());
        match result {
            Err(RouterError::InsufficientLiquidity { .. }) => (),
            _ => panic!("Expected InsufficientLiquidity error"),
        }
    }

    #[test]
    fn test_estimate_gas_no_hook() {
        let pool = create_test_pool(
            Address::from_low_u64_be(1),
            Address::from_low_u64_be(2),
            30,
            1_000_000u128,
        );

        let gas = estimate_swap_gas(&pool, 0);
        assert_eq!(gas, 80_000);

        let gas_with_bins = estimate_swap_gas(&pool, 3);
        assert_eq!(gas_with_bins, 80_000 + 3 * 20_000);
    }

    #[test]
    fn test_estimate_gas_with_hook() {
        let pool = PoolEdge::with_hook(
            [1u8; 32],
            Address::from_low_u64_be(1),
            Address::from_low_u64_be(2),
            10,
            BIN_OFFSET,
            30,
            10,
            1_000_000u128,
            Address::from_low_u64_be(999),
        );

        let gas = estimate_swap_gas(&pool, 0);
        assert_eq!(gas, 80_000 + 50_000);
    }
}
