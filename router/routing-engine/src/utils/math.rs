use ethers::types::U256;

/// Calculate sqrt using Newton's method for U256
pub fn sqrt_u256(value: U256) -> U256 {
    if value.is_zero() {
        return U256::zero();
    }

    let mut z = value;
    let mut x = value / 2 + 1;

    while x < z {
        z = x;
        x = (value / x + x) / 2;
    }

    z
}

/// Calculate percentage
pub fn calculate_percentage(part: U256, total: U256) -> f64 {
    if total.is_zero() {
        return 0.0;
    }

    let part_f64 = part.as_u128() as f64;
    let total_f64 = total.as_u128() as f64;

    (part_f64 / total_f64) * 100.0
}

/// Apply slippage to amount
pub fn apply_slippage(amount: U256, slippage_bps: u32) -> U256 {
    let slippage = U256::from(slippage_bps);
    let basis_points = U256::from(10000);

    amount * (basis_points - slippage) / basis_points
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_sqrt() {
        assert_eq!(sqrt_u256(U256::from(0)), U256::from(0));
        assert_eq!(sqrt_u256(U256::from(1)), U256::from(1));
        assert_eq!(sqrt_u256(U256::from(4)), U256::from(2));
        assert_eq!(sqrt_u256(U256::from(9)), U256::from(3));
        assert_eq!(sqrt_u256(U256::from(16)), U256::from(4));
    }

    #[test]
    fn test_slippage() {
        let amount = U256::from(1000);
        // 0.5% slippage (50 bps)
        let result = apply_slippage(amount, 50);
        assert_eq!(result, U256::from(995));
    }
}
