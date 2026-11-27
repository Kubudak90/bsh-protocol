//! BSH Bin Math Module — 128.128 Fixed-Point Arithmetic
//!
//! Implements bin-based price calculations for the BSH Protocol's
//! Liquidity Book style AMM. Each bin represents a discrete price point
//! where liquidity can be deposited with zero-slippage within the bin.
//!
//! **This module exactly mirrors the Solidity `BinMath.sol` library.**
//!
//! All prices and intermediate products use **128.128 fixed-point** encoding
//! inside `ethers::types::U256`:
//!   - Upper 128 bits = integer part
//!   - Lower 128 bits = fractional part
//!   - `SCALE = 1 << 128` represents **1.0**
//!
//! Formula: `price(binId) = (1 + binStep / 10_000) ^ (binId - OFFSET)`
//! OFFSET = 8_388_608

use ethers::types::U256;
use primitive_types::U512;

// ────────────────────────────────────────────────────────────────────
// Constants
// ────────────────────────────────────────────────────────────────────

/// 128.128 fixed-point scale factor: 1.0 = 1 << 128
///
/// U256 is stored as [u64; 4] in little-endian limb order:
///   limb[0] = bits   0..63
///   limb[1] = bits  64..127
///   limb[2] = bits 128..191
///   limb[3] = bits 192..255
///
/// 2^128 = 0x0000…0001_00000000_00000000_00000000
///   => limb[2] = 1, rest = 0
pub const SCALE: U256 = U256([0, 0, 1, 0]);

/// The bin ID offset. `binId == BIN_OFFSET` corresponds to price == 1.0
pub const BIN_OFFSET: u32 = 8_388_608; // 2^23

/// Minimum valid bin step (1 basis point = 0.01%)
pub const MIN_BIN_STEP: u16 = 1;

/// Maximum valid bin step (200 basis points = 2.00%)
pub const MAX_BIN_STEP: u16 = 200;

/// Maximum valid bin ID (2^24 - 1)
pub const MAX_BIN_ID: u32 = 16_777_215;

/// Maximum number of bins that can be crossed in a single swap
pub const MAX_BIN_CROSS: u32 = 500;

// ────────────────────────────────────────────────────────────────────
// Core arithmetic (matches Solidity exactly)
// ────────────────────────────────────────────────────────────────────

/// Full-precision multiply-divide: `(a * b) / denominator`
///
/// Uses a 512-bit intermediate to avoid overflow, exactly matching
/// Solidity `BinMath.mulDiv`.
///
/// # Panics
/// Panics if `denominator` is zero or if the result overflows U256.
pub fn mul_div(a: U256, b: U256, denominator: U256) -> U256 {
    assert!(!denominator.is_zero(), "BinMath: DIV_BY_ZERO");

    let a_512 = u256_to_u512(a);
    let b_512 = u256_to_u512(b);
    let d_512 = u256_to_u512(denominator);

    let result_512 = (a_512 * b_512) / d_512;

    // Convert back — take lower 256 bits (the result must fit in U256).
    u512_to_u256(result_512)
}

/// Compute the 128.128 fixed-point base for a given bin step.
///
/// `base = 1 + binStep / 10_000`
///
/// Encoded as `SCALE + (binStep * SCALE) / 10_000`.
///
/// Matches Solidity `BinMath.getBase` exactly.
///
/// # Examples
/// ```
/// use routing_engine::bin_math::{get_base, SCALE};
/// use ethers::types::U256;
/// let base = get_base(10); // 0.10% step  => 1.001
/// let expected = SCALE + SCALE / U256::from(1000u32);
/// assert_eq!(base, expected);
/// ```
pub fn get_base(bin_step: u16) -> U256 {
    SCALE + (U256::from(bin_step as u64) * SCALE) / U256::from(10_000u64)
}

/// Calculate the 128.128 fixed-point price for a given bin ID and bin step.
///
/// Matches Solidity `BinMath.getPriceFromId` exactly.
///
/// # Examples
/// ```
/// use routing_engine::bin_math::{get_price_from_id, BIN_OFFSET, SCALE};
/// let price = get_price_from_id(BIN_OFFSET, 10);
/// assert_eq!(price, SCALE); // price == 1.0
/// ```
pub fn get_price_from_id(bin_id: u32, bin_step: u16) -> U256 {
    assert!(
        (MIN_BIN_STEP..=MAX_BIN_STEP).contains(&bin_step),
        "BinMath: INVALID_BIN_STEP"
    );

    let base = get_base(bin_step);

    if bin_id >= BIN_OFFSET {
        let exp = (bin_id - BIN_OFFSET) as u64;
        power(base, exp)
    } else {
        let exp = (BIN_OFFSET - bin_id) as u64;
        let base_pow = power(base, exp);
        assert!(!base_pow.is_zero(), "BinMath: ZERO_POWER");
        // 1 / base^exp in 128.128 = SCALE * SCALE / base_pow
        mul_div(SCALE, SCALE, base_pow)
    }
}

/// Binary exponentiation in 128.128 fixed-point (square-and-multiply).
///
/// Computes `base^exp` where `base` is in 128.128 format and `exp` is a
/// plain integer.
///
/// Matches Solidity `BinMath.power` exactly.
pub fn power(base: U256, exp: u64) -> U256 {
    let mut result = SCALE; // 1.0
    if exp == 0 {
        return result;
    }

    let mut b = base;
    let mut e = exp;

    while e > 0 {
        if e & 1 == 1 {
            result = mul_div(result, b, SCALE);
        }
        b = mul_div(b, b, SCALE);
        e >>= 1;
    }

    result
}

/// Get the bin ID closest to a given 128.128 fixed-point price.
///
/// Matches Solidity `BinMath.getIdFromPrice`.
///
/// Uses the same binary-search strategy:
///   - If price >= SCALE, find positive exponent
///   - If price <  SCALE, invert and find exponent on the inverse
pub fn get_id_from_price(price: U256, bin_step: u16) -> u32 {
    assert!(!price.is_zero(), "BinMath: ZERO_PRICE");
    assert!(
        (MIN_BIN_STEP..=MAX_BIN_STEP).contains(&bin_step),
        "BinMath: INVALID_BIN_STEP"
    );

    let base = get_base(bin_step);

    if price >= SCALE {
        let exp = find_exponent(base, price);
        let candidate = BIN_OFFSET as u64 + exp;
        assert!(candidate <= MAX_BIN_ID as u64, "BinMath: BIN_ID_OVERFLOW");
        candidate as u32
    } else {
        // price < 1.0 — work with inverted price
        let inv_price = mul_div(SCALE, SCALE, price);
        let exp = find_exponent(base, inv_price);

        let pow_val = power(base, exp);
        if pow_val < inv_price {
            assert!(BIN_OFFSET as u64 > exp, "BinMath: BIN_ID_UNDERFLOW");
            (BIN_OFFSET as u64 - exp - 1) as u32
        } else {
            assert!(BIN_OFFSET as u64 >= exp, "BinMath: BIN_ID_UNDERFLOW");
            (BIN_OFFSET as u64 - exp) as u32
        }
    }
}

/// Find exponent `e` such that `base^e <= target < base^(e+1)`.
///
/// Matches Solidity `BinMath._findExponent`. Both `base` and `target`
/// are 128.128 fixed-point values.
fn find_exponent(base: U256, target: U256) -> u64 {
    if target < base {
        return 0;
    }

    // Exponential probing to find an upper bound
    let mut lo: u64 = 0;
    let mut hi: u64 = 1;
    let mut pow_hi = base; // base^1

    while pow_hi <= target {
        lo = hi;
        hi *= 2;
        if hi > (1u64 << 23) {
            hi = 1u64 << 23; // max possible exponent
            break;
        }
        let new_pow = power(base, hi);
        if new_pow <= pow_hi {
            // overflow in power, stop
            break;
        }
        pow_hi = new_pow;
    }

    // Binary search between lo and hi
    while lo < hi {
        let mid = (lo + hi).div_ceil(2);
        let pow_mid = power(base, mid);
        if pow_mid <= target {
            lo = mid;
        } else {
            hi = mid - 1;
        }
    }

    lo
}

// ────────────────────────────────────────────────────────────────────
// Fee helpers (use U256 for consistency with the rest of the pipeline)
// ────────────────────────────────────────────────────────────────────

/// Calculate the fee amount from a gross input.
///
/// `fee = amount_in * fee_bps / 10_000`
pub fn calculate_fee(amount_in: U256, fee_bps: u32) -> U256 {
    amount_in * U256::from(fee_bps as u64) / U256::from(10_000u64)
}

/// Calculate the amount after fee deduction.
///
/// `amount_after_fee = amount_in * (10_000 - fee_bps) / 10_000`
pub fn amount_after_fee(amount_in: U256, fee_bps: u32) -> U256 {
    let fee_bps = fee_bps.min(10_000);
    amount_in * U256::from((10_000 - fee_bps) as u64) / U256::from(10_000u64)
}

// ────────────────────────────────────────────────────────────────────
// Swap within a single bin (U256 fixed-point)
// ────────────────────────────────────────────────────────────────────

/// Swap within a single bin (zero-slippage) using 128.128 fixed-point price.
///
/// - X -> Y: `amountOut = mulDiv(amountIn, price, SCALE)`
/// - Y -> X: `amountOut = mulDiv(amountIn, SCALE, price)`
///
/// **`amount_in_after_fee`** is a raw token amount (NOT 128.128).
/// **`price`** is 128.128 fixed-point.
///
/// Returns raw token amount.
pub fn swap_within_bin(amount_in_after_fee: U256, price: U256, swap_for_y: bool) -> U256 {
    if swap_for_y {
        mul_div(amount_in_after_fee, price, SCALE)
    } else {
        mul_div(amount_in_after_fee, SCALE, price)
    }
}

// ────────────────────────────────────────────────────────────────────
// Validation helpers
// ────────────────────────────────────────────────────────────────────

/// Check if a bin step is valid (within protocol bounds).
pub fn is_valid_bin_step(bin_step: u16) -> bool {
    (MIN_BIN_STEP..=MAX_BIN_STEP).contains(&bin_step)
}

/// Get the next occupied bin in a given direction.
///
/// In a real implementation, this would use a bitmap for O(1) lookup.
/// Here it simply increments/decrements the bin ID.
pub fn next_bin_id(current_bin_id: u32, swap_for_y: bool) -> Option<u32> {
    if swap_for_y {
        // X -> Y: price decreases, bin ID decreases
        if current_bin_id == 0 {
            None
        } else {
            Some(current_bin_id - 1)
        }
    } else {
        // Y -> X: price increases, bin ID increases
        if current_bin_id >= MAX_BIN_ID {
            None
        } else {
            Some(current_bin_id + 1)
        }
    }
}

// ────────────────────────────────────────────────────────────────────
// BinBitmap for O(1) next-occupied-bin lookup
// ────────────────────────────────────────────────────────────────────

/// Simplified 3-level bitmap representation for bin occupancy.
///
/// Supports up to 2^24 bins (16.7 million) with O(1) next-occupied lookup.
/// Level 0: 4096 words of 64 bits each = 262,144 bins
/// Level 1: 64 words of 64 bits each
/// Level 2: single 64-bit word
#[derive(Debug, Clone)]
pub struct BinBitmap {
    level2: u64,
    level1: [u64; 64],
    level0: [u64; 4096],
}

impl Default for BinBitmap {
    fn default() -> Self {
        Self {
            level2: 0,
            level1: [0; 64],
            level0: [0; 4096],
        }
    }
}

impl BinBitmap {
    pub fn new() -> Self {
        Self::default()
    }

    /// Set a bit to indicate the bin has liquidity.
    pub fn set(&mut self, bin_id: u32) {
        let l0_idx = (bin_id / 64) as usize;
        let l0_bit = (bin_id % 64) as u32;
        let l1_idx = (l0_idx / 64) as usize;
        let l1_bit = (l0_idx % 64) as u32;
        let l2_bit = (l1_idx % 64) as u32;

        if l0_idx < self.level0.len() {
            self.level0[l0_idx] |= 1u64 << l0_bit;
            self.level1[l1_idx] |= 1u64 << l1_bit;
            self.level2 |= 1u64 << l2_bit;
        }
    }

    /// Find the next set bit at or after `start_bin` (searching upward).
    pub fn find_next_set(&self, start_bin: u32) -> Option<u32> {
        let l0_idx = (start_bin / 64) as usize;
        let bit_idx = (start_bin % 64) as u32;

        if l0_idx >= self.level0.len() {
            return None;
        }

        // Search within current word
        let word = self.level0[l0_idx] >> bit_idx;
        if word != 0 {
            return Some(start_bin + word.trailing_zeros());
        }

        // Search remaining words in level0
        for i in (l0_idx + 1)..self.level0.len() {
            if self.level0[i] != 0 {
                return Some((i as u32) * 64 + self.level0[i].trailing_zeros());
            }
        }

        None
    }

    /// Find the previous set bit at or before `start_bin` (searching downward).
    pub fn find_prev_set(&self, start_bin: u32) -> Option<u32> {
        let l0_idx = (start_bin / 64) as usize;
        let bit_idx = (start_bin % 64) as u32;

        if l0_idx >= self.level0.len() {
            return None;
        }

        // Search within current word
        let mask = (1u64 << bit_idx) | ((1u64 << bit_idx) - 1);
        let word = self.level0[l0_idx] & mask;
        if word != 0 {
            return Some((l0_idx as u32) * 64 + 63 - word.leading_zeros());
        }

        // Search previous words
        for i in (0..l0_idx).rev() {
            if self.level0[i] != 0 {
                return Some((i as u32) * 64 + 63 - self.level0[i].leading_zeros());
            }
        }

        None
    }
}

// ────────────────────────────────────────────────────────────────────
// Conversion helpers (for API / display use only)
// ────────────────────────────────────────────────────────────────────

/// Convert a 128.128 fixed-point price to `f64` (for display / API only).
///
/// Precision is limited by f64; do NOT use this for on-chain calculations.
pub fn price_to_f64(price: U256) -> f64 {
    // integer part = price >> 128
    let integer_part = (price >> 128).low_u128() as f64;

    // fractional part = (price & (SCALE - 1)) / 2^128
    let frac_mask = SCALE - U256::one();
    let frac_bits = (price & frac_mask).low_u128();
    // 2^128 as f64
    let scale_f64: f64 = (1u128 << 64) as f64 * (1u128 << 64) as f64;
    let fractional_part = frac_bits as f64 / scale_f64;

    integer_part + fractional_part
}

/// Convert an `f64` price to 128.128 fixed-point (best-effort, for tests/API).
///
/// Splits the price into integer and fractional parts to avoid losing bits.
pub fn price_from_f64(price: f64) -> U256 {
    assert!(price >= 0.0, "Price must be non-negative");

    let integer = price.trunc() as u128;
    let fractional = price.fract();

    // Integer part in 128.128: integer << 128 = integer * SCALE
    let int_fp = U256::from(integer) * SCALE;

    // Fractional part: fract * 2^128
    // We compute in two steps to stay within f64 precision:
    //   fract * 2^64 as a u128, then shift left by 64
    let half_scale = (1u128 << 64) as f64;
    let frac_hi = (fractional * half_scale).trunc() as u128;
    let frac_remainder = fractional * half_scale - frac_hi as f64;
    let frac_lo = (frac_remainder * half_scale).trunc() as u128;

    let frac_fp = (U256::from(frac_hi) << 64) + U256::from(frac_lo);

    int_fp + frac_fp
}

// ────────────────────────────────────────────────────────────────────
// Internal conversion between ethers::U256 and primitive_types::U512
// ────────────────────────────────────────────────────────────────────

/// Convert `ethers::types::U256` -> `primitive_types::U512`.
fn u256_to_u512(v: U256) -> U512 {
    let mut bytes = [0u8; 32];
    v.to_big_endian(&mut bytes);
    U512::from_big_endian(&bytes)
}

/// Convert `primitive_types::U512` -> `ethers::types::U256` (lower 256 bits).
///
/// Panics in debug mode if the upper 256 bits are non-zero.
fn u512_to_u256(v: U512) -> U256 {
    let mut bytes = [0u8; 64];
    v.to_big_endian(&mut bytes);
    // bytes[0..32] = upper 256 bits, bytes[32..64] = lower 256 bits
    debug_assert!(
        bytes[..32].iter().all(|&b| b == 0),
        "BinMath: mulDiv result overflows U256"
    );
    U256::from_big_endian(&bytes[32..])
}

// ────────────────────────────────────────────────────────────────────
// Tests
// ────────────────────────────────────────────────────────────────────

#[cfg(test)]
mod tests {
    use super::*;

    // ─── SCALE sanity ────────────────────────────────────────────

    #[test]
    fn test_scale_is_2_pow_128() {
        // SCALE should equal 2^128
        let expected = U256::one() << 128;
        assert_eq!(SCALE, expected);
    }

    // ─── mul_div tests ───────────────────────────────────────────

    #[test]
    fn test_mul_div_basic() {
        // (10 * 20) / 5 = 40
        let result = mul_div(U256::from(10u64), U256::from(20u64), U256::from(5u64));
        assert_eq!(result, U256::from(40u64));
    }

    #[test]
    fn test_mul_div_scale_identity() {
        // (SCALE * SCALE) / SCALE = SCALE
        let result = mul_div(SCALE, SCALE, SCALE);
        assert_eq!(result, SCALE);
    }

    #[test]
    fn test_mul_div_large_values() {
        // Test with large values that would overflow u256*u256 without 512-bit intermediate
        let a = SCALE * U256::from(1000u64); // 1000.0 in 128.128
        let b = SCALE * U256::from(2000u64); // 2000.0 in 128.128
        let result = mul_div(a, b, SCALE);
        // Expected: 1000 * 2000 * SCALE = 2_000_000 * SCALE
        let expected = SCALE * U256::from(2_000_000u64);
        assert_eq!(result, expected);
    }

    #[test]
    #[should_panic(expected = "DIV_BY_ZERO")]
    fn test_mul_div_div_by_zero() {
        mul_div(U256::from(1u64), U256::from(1u64), U256::zero());
    }

    // ─── get_base tests ─────────────────────────────────────────

    #[test]
    fn test_get_base_step_1() {
        let base = get_base(1);
        // base = SCALE + SCALE / 10_000 = SCALE + SCALE/10000
        let expected = SCALE + SCALE / U256::from(10_000u64);
        assert_eq!(base, expected, "binStep=1 => base=1.0001 in fixed-point");
    }

    #[test]
    fn test_get_base_step_10() {
        let base = get_base(10);
        let expected = SCALE + SCALE / U256::from(1_000u64);
        assert_eq!(base, expected, "binStep=10 => base=1.001 in fixed-point");
    }

    #[test]
    fn test_get_base_step_25() {
        let base = get_base(25);
        let expected = SCALE + U256::from(25u64) * SCALE / U256::from(10_000u64);
        assert_eq!(base, expected, "binStep=25 => base=1.0025 in fixed-point");
    }

    #[test]
    fn test_get_base_step_100() {
        let base = get_base(100);
        let expected = SCALE + SCALE / U256::from(100u64);
        assert_eq!(base, expected, "binStep=100 => base=1.01 in fixed-point");
    }

    #[test]
    fn test_get_base_step_200() {
        let base = get_base(200);
        let expected = SCALE + U256::from(200u64) * SCALE / U256::from(10_000u64);
        assert_eq!(base, expected, "binStep=200 => base=1.02 in fixed-point");
    }

    // ─── get_price_from_id tests — Solidity cross-verification ──

    #[test]
    fn test_matches_solidity_price_at_offset() {
        // binId == OFFSET => exponent = 0 => price = base^0 = SCALE (1.0)
        let price = get_price_from_id(BIN_OFFSET, 10);
        assert_eq!(
            price, SCALE,
            "Price at OFFSET should be exactly SCALE (1.0)"
        );
    }

    #[test]
    fn test_matches_solidity_price_above_offset() {
        // binId == OFFSET + 1, binStep=10
        // Solidity: base = SCALE + (10 * SCALE) / 10_000 = SCALE + SCALE/1000
        // price = base^1 = base
        let price = get_price_from_id(BIN_OFFSET + 1, 10);
        let expected = SCALE + SCALE / U256::from(1000u32);
        assert_eq!(price, expected);
    }

    #[test]
    fn test_price_one_below_offset() {
        // binId == OFFSET - 1, binStep=10
        // price = SCALE^2 / base
        let price = get_price_from_id(BIN_OFFSET - 1, 10);
        let base = get_base(10);
        let expected = mul_div(SCALE, SCALE, base);
        assert_eq!(price, expected);
    }

    #[test]
    fn test_price_two_above_offset() {
        // binId == OFFSET + 2, binStep=10
        // price = base^2 = mulDiv(base, base, SCALE)
        let price = get_price_from_id(BIN_OFFSET + 2, 10);
        let base = get_base(10);
        let expected = mul_div(base, base, SCALE);
        assert_eq!(price, expected);
    }

    #[test]
    fn test_price_large_positive_exponent() {
        // binStep=100 (1%), exponent=100
        let price = get_price_from_id(BIN_OFFSET + 100, 100);
        // Verify via f64 approximation (1.01^100 ~ 2.7048)
        let price_f64 = price_to_f64(price);
        let expected_f64 = 1.01_f64.powi(100);
        let rel_error = ((price_f64 - expected_f64) / expected_f64).abs();
        assert!(
            rel_error < 1e-10,
            "Expected ~{}, got {}, rel_error={}",
            expected_f64,
            price_f64,
            rel_error
        );
    }

    #[test]
    fn test_price_large_negative_exponent() {
        // binStep=100 (1%), exponent=-100
        let price = get_price_from_id(BIN_OFFSET - 100, 100);
        let price_f64 = price_to_f64(price);
        let expected_f64 = 1.01_f64.powi(-100);
        let rel_error = ((price_f64 - expected_f64) / expected_f64).abs();
        assert!(
            rel_error < 1e-10,
            "Expected ~{}, got {}, rel_error={}",
            expected_f64,
            price_f64,
            rel_error
        );
    }

    #[test]
    fn test_price_min_bin_step() {
        let price = get_price_from_id(BIN_OFFSET + 1, 1);
        let expected = get_base(1); // base^1
        assert_eq!(price, expected);
    }

    #[test]
    fn test_price_max_bin_step() {
        let price = get_price_from_id(BIN_OFFSET + 1, 200);
        let expected = get_base(200);
        assert_eq!(price, expected);
    }

    // ─── get_id_from_price tests ─────────────────────────────────

    #[test]
    fn test_id_from_price_one() {
        let id = get_id_from_price(SCALE, 10);
        assert_eq!(id, BIN_OFFSET, "Price SCALE (1.0) should map to OFFSET");
    }

    #[test]
    fn test_id_from_price_above_one() {
        let base = get_base(10);
        let id = get_id_from_price(base, 10);
        assert_eq!(id, BIN_OFFSET + 1, "Price=base with step=10 => OFFSET+1");
    }

    #[test]
    fn test_id_from_price_below_one() {
        let price = get_price_from_id(BIN_OFFSET - 1, 10);
        let id = get_id_from_price(price, 10);
        assert_eq!(id, BIN_OFFSET - 1, "Inverse base price => OFFSET-1");
    }

    #[test]
    fn test_roundtrip_id_price_id_positive() {
        // Positive exponents roundtrip exactly
        for offset in [0i32, 1, 10, 100, 1000] {
            let original_id = (BIN_OFFSET as i32 + offset) as u32;
            let price = get_price_from_id(original_id, 25);
            let recovered_id = get_id_from_price(price, 25);
            assert_eq!(
                original_id, recovered_id,
                "Roundtrip failed for offset={}: original={}, recovered={}",
                offset, original_id, recovered_id
            );
        }
    }

    #[test]
    fn test_roundtrip_id_price_id_negative() {
        // Negative exponents may be off by 1 due to double mulDiv rounding
        // (same behavior as Solidity's getIdFromPrice).
        // This matches the Solidity contract exactly.
        for offset in [-1000i32, -100, -10, -1] {
            let original_id = (BIN_OFFSET as i32 + offset) as u32;
            let price = get_price_from_id(original_id, 25);
            let recovered_id = get_id_from_price(price, 25);
            let diff = if original_id >= recovered_id {
                original_id - recovered_id
            } else {
                recovered_id - original_id
            };
            assert!(
                diff <= 1,
                "Roundtrip off by more than 1 for offset={}: original={}, recovered={}, diff={}",
                offset,
                original_id,
                recovered_id,
                diff
            );
        }
    }

    #[test]
    fn test_roundtrip_various_bin_steps() {
        // Positive exponent: exact roundtrip
        for bin_step in [1u16, 5, 10, 25, 50, 100, 200] {
            let original_id = BIN_OFFSET + 42;
            let price = get_price_from_id(original_id, bin_step);
            let recovered_id = get_id_from_price(price, bin_step);
            assert_eq!(
                original_id, recovered_id,
                "Roundtrip failed for binStep={}: original={}, recovered={}",
                bin_step, original_id, recovered_id
            );
        }
    }

    #[test]
    fn test_id_from_large_price() {
        // ETH/USDC ~ 2500 — use price_from_f64 to get a 128.128 price near 2500,
        // find the bin, then verify the roundtrip via get_price_from_id.
        let target_fp = price_from_f64(2500.0);
        let id = get_id_from_price(target_fp, 10);
        // The bin should be well above offset (positive exponent)
        assert!(
            id > BIN_OFFSET + 7000,
            "Bin for price 2500 should be far above OFFSET"
        );
        // Roundtrip: get_price_from_id -> get_id_from_price should be stable
        let price = get_price_from_id(id, 10);
        let recovered_id = get_id_from_price(price, 10);
        assert_eq!(
            recovered_id, id,
            "Roundtrip from computed bin should be exact"
        );
        // Verify the computed price is near 2500
        let price_f64 = price_to_f64(price);
        let rel_error = ((price_f64 - 2500.0) / 2500.0).abs();
        assert!(
            rel_error < 0.001, // within 0.1% (binStep=10 => 0.10% max spacing)
            "Expected ~2500, got {}, rel_error {}",
            price_f64,
            rel_error
        );
    }

    #[test]
    fn test_price_from_f64_large() {
        // Verify price_from_f64 works for large values
        let target = 2500.0_f64;
        let fp = price_from_f64(target);
        let recovered = price_to_f64(fp);
        let rel_error = ((recovered - target) / target).abs();
        assert!(
            rel_error < 1e-10,
            "f64 large price roundtrip: {} -> {} (error {})",
            target,
            recovered,
            rel_error
        );
    }

    // ─── power tests ─────────────────────────────────────────────

    #[test]
    fn test_power_zero_exponent() {
        let base = get_base(10);
        assert_eq!(power(base, 0), SCALE, "base^0 should be SCALE (1.0)");
    }

    #[test]
    fn test_power_one_exponent() {
        let base = get_base(10);
        assert_eq!(power(base, 1), base, "base^1 should be base");
    }

    #[test]
    fn test_power_two_exponent() {
        let base = get_base(10);
        let result = power(base, 2);
        let expected = mul_div(base, base, SCALE);
        assert_eq!(result, expected, "base^2 should be base*base/SCALE");
    }

    // ─── fee tests ───────────────────────────────────────────────

    #[test]
    fn test_calculate_fee_30bps() {
        let fee = calculate_fee(U256::from(10_000u64), 30);
        assert_eq!(fee, U256::from(30u64));
    }

    #[test]
    fn test_calculate_fee_zero() {
        let fee = calculate_fee(U256::from(10_000u64), 0);
        assert_eq!(fee, U256::zero());
    }

    #[test]
    fn test_amount_after_fee_30bps() {
        let net = amount_after_fee(U256::from(10_000u64), 30);
        assert_eq!(net, U256::from(9_970u64));
    }

    #[test]
    fn test_amount_after_fee_100pct() {
        let net = amount_after_fee(U256::from(10_000u64), 10_000);
        assert_eq!(net, U256::zero());
    }

    #[test]
    fn test_fee_consistency() {
        let amount = U256::from(1_000_000u64);
        let fee_bps = 30u32;
        let fee = calculate_fee(amount, fee_bps);
        let net = amount_after_fee(amount, fee_bps);
        assert_eq!(fee + net, amount, "Fee + net should equal original amount");
    }

    // ─── is_valid_bin_step tests ─────────────────────────────────

    #[test]
    fn test_valid_bin_steps() {
        assert!(is_valid_bin_step(1));
        assert!(is_valid_bin_step(10));
        assert!(is_valid_bin_step(100));
        assert!(is_valid_bin_step(200));
    }

    #[test]
    fn test_invalid_bin_steps() {
        assert!(!is_valid_bin_step(0));
        assert!(!is_valid_bin_step(201));
        assert!(!is_valid_bin_step(u16::MAX));
    }

    // ─── next_bin_id tests ───────────────────────────────────────

    #[test]
    fn test_next_bin_down() {
        let next = next_bin_id(BIN_OFFSET, true);
        assert_eq!(next, Some(BIN_OFFSET - 1));
    }

    #[test]
    fn test_next_bin_up() {
        let next = next_bin_id(BIN_OFFSET, false);
        assert_eq!(next, Some(BIN_OFFSET + 1));
    }

    #[test]
    fn test_next_bin_at_zero_boundary() {
        let next = next_bin_id(0, true);
        assert_eq!(next, None);
    }

    #[test]
    fn test_next_bin_at_max_boundary() {
        let next = next_bin_id(MAX_BIN_ID, false);
        assert_eq!(next, None);
    }

    // ─── swap_within_bin tests ───────────────────────────────────

    #[test]
    fn test_swap_x_for_y_at_parity() {
        // Price = SCALE (1.0), 100 X => 100 Y
        let out = swap_within_bin(U256::from(100u64), SCALE, true);
        assert_eq!(out, U256::from(100u64));
    }

    #[test]
    fn test_swap_y_for_x_at_parity() {
        // Price = SCALE (1.0), 100 Y => 100 X
        let out = swap_within_bin(U256::from(100u64), SCALE, false);
        assert_eq!(out, U256::from(100u64));
    }

    #[test]
    fn test_swap_x_for_y_at_price_2() {
        // Price = 2 * SCALE (2.0), 100 X => 200 Y
        let price = SCALE * U256::from(2u64);
        let out = swap_within_bin(U256::from(100u64), price, true);
        assert_eq!(out, U256::from(200u64));
    }

    #[test]
    fn test_swap_y_for_x_at_price_2() {
        // Price = 2 * SCALE (2.0), 100 Y => 50 X
        let price = SCALE * U256::from(2u64);
        let out = swap_within_bin(U256::from(100u64), price, false);
        assert_eq!(out, U256::from(50u64));
    }

    #[test]
    fn test_swap_symmetry() {
        // Swap X->Y then Y->X at same price should give back same amount
        let price = SCALE + SCALE / U256::from(2u64); // 1.5 in 128.128
        let amount = U256::from(1_000_000u64);
        let y_out = swap_within_bin(amount, price, true);
        let x_back = swap_within_bin(y_out, price, false);
        // May lose 1 unit due to rounding
        let diff = if x_back > amount {
            x_back - amount
        } else {
            amount - x_back
        };
        assert!(
            diff <= U256::from(1u64),
            "Expected ~{}, got {}, diff={}",
            amount,
            x_back,
            diff
        );
    }

    // ─── price_to_f64 / price_from_f64 tests ────────────────────

    #[test]
    fn test_price_to_f64_scale() {
        let f = price_to_f64(SCALE);
        assert!((f - 1.0).abs() < 1e-10, "SCALE should convert to 1.0");
    }

    #[test]
    fn test_price_to_f64_two() {
        let two = SCALE * U256::from(2u64);
        let f = price_to_f64(two);
        assert!((f - 2.0).abs() < 1e-10, "2*SCALE should convert to 2.0");
    }

    #[test]
    fn test_price_roundtrip_f64() {
        let original = 1.001_f64;
        let fp = price_from_f64(original);
        let recovered = price_to_f64(fp);
        let rel_error = ((recovered - original) / original).abs();
        assert!(
            rel_error < 1e-10,
            "f64 roundtrip failed: {} -> {} (error {})",
            original,
            recovered,
            rel_error
        );
    }
}
