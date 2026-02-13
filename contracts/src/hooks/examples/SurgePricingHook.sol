// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BaseHook} from "../BaseHook.sol";
import {IHook} from "../../interfaces/IHook.sol";
import {IPoolManager} from "../../interfaces/IPoolManager.sol";
import {PoolKey} from "../../interfaces/Types.sol";
import {PoolKeyLib} from "../../libraries/PoolKeyLib.sol";

/// @title SurgePricingHook
/// @notice Dynamic fee hook that increases swap fees during periods of high volatility.
/// @dev Tier 1 hook (fee modification). Tracks an exponential moving average (EMA) of
///      bins crossed per swap. When the EMA exceeds configurable thresholds, the swap
///      fee is multiplied to protect liquidity providers from impermanent loss during
///      volatile market conditions.
///
///      Fee tiers:
///        - Normal (EMA < 3 bins):   1x baseFee
///        - Elevated (3-9 bins):     2x baseFee
///        - Surge (>= 10 bins):      5x baseFee
///
///      The fee is always capped at MAX_FEE (500 bps = 5%).
contract SurgePricingHook is BaseHook {
    using PoolKeyLib for PoolKey;

    // ═══════════════════ DATA STRUCTURES ═══════════════════

    /// @notice Per-pool volatility tracking state.
    /// @param lastUpdateTimestamp The timestamp of the last EMA update.
    /// @param emaVolatility The exponential moving average of bins crossed, scaled by 1e18.
    /// @param lastActiveBinId The active bin ID after the most recent swap.
    struct VolatilityState {
        uint64 lastUpdateTimestamp;
        uint128 emaVolatility;
        uint24 lastActiveBinId;
    }

    // ═══════════════════ CONSTANTS ═══════════════════

    /// @notice EMA smoothing factor: 200/1000 = 20% weight to new data.
    uint128 public constant EMA_ALPHA = 200;

    /// @notice Below this EMA threshold (in bins), fee stays at base level.
    uint128 public constant LOW_VOL_THRESHOLD = 3;

    /// @notice Above this EMA threshold (in bins), surge pricing activates.
    uint128 public constant HIGH_VOL_THRESHOLD = 10;

    /// @notice Maximum allowed fee in basis points (5%).
    uint24 public constant MAX_FEE = 500;

    /// @notice Fee multiplier for elevated volatility regime.
    uint24 public constant FEE_MULTIPLIER_ELEVATED = 2;

    /// @notice Fee multiplier for surge volatility regime.
    uint24 public constant FEE_MULTIPLIER_SURGE = 5;

    // ═══════════════════ STATE ═══════════════════

    /// @notice Volatility state for each pool, keyed by pool ID.
    mapping(bytes32 poolId => VolatilityState) public volatilityStates;

    // ═══════════════════ EVENTS ═══════════════════

    /// @notice Emitted when the EMA volatility is updated for a pool.
    /// @param poolId The pool whose volatility was updated.
    /// @param emaVolatility The new EMA value (scaled by 1e18).
    /// @param binsCrossed The number of bins crossed in the triggering swap.
    event VolatilityUpdated(bytes32 indexed poolId, uint128 emaVolatility, uint24 binsCrossed);

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    /// @param _poolManager The BSH Protocol PoolManager singleton.
    constructor(IPoolManager _poolManager) BaseHook(_poolManager) {}

    // ═══════════════════ HOOK CALLBACKS ═══════════════════

    /// @notice Calculate the dynamic fee based on recent volatility.
    /// @dev Called by PoolManager during fee resolution. Returns 0 if no history
    ///      exists, which tells PoolManager to use the pool's base fee.
    /// @param key The pool key.
    /// @return fee The dynamic fee in basis points, or 0 to use the base fee.
    function getDynamicFee(
        PoolKey calldata key,
        bool, /* swapForY */
        uint128 /* amountIn */
    ) external view override returns (uint24 fee) {
        bytes32 poolId = key.toId();
        VolatilityState memory state = volatilityStates[poolId];

        // No history yet: return 0 so PoolManager uses the pool's baseFee
        if (state.lastUpdateTimestamp == 0) {
            return 0;
        }

        // Get the pool's base fee from PoolManager
        (, uint24 baseFee,,) = poolManager.getPool(poolId);

        // Determine the fee multiplier based on EMA volatility
        uint128 emaBins = state.emaVolatility / 1e18;

        if (emaBins < LOW_VOL_THRESHOLD) {
            // Normal regime: standard fee
            fee = baseFee;
        } else if (emaBins < HIGH_VOL_THRESHOLD) {
            // Elevated regime: 2x fee
            fee = baseFee * FEE_MULTIPLIER_ELEVATED;
        } else {
            // Surge regime: 5x fee
            fee = baseFee * FEE_MULTIPLIER_SURGE;
        }

        // Cap at maximum fee
        if (fee > MAX_FEE) {
            fee = MAX_FEE;
        }
    }

    /// @notice Track volatility after each swap by updating the EMA.
    /// @dev Calculates the absolute number of bins crossed since the last swap
    ///      and blends it into the EMA using the configured alpha.
    function afterSwap(
        address, /* sender */
        PoolKey calldata key,
        bool, /* swapForY */
        uint128, /* amountIn */
        uint128, /* amountOut */
        uint24 activeBinId
    ) external override onlyPoolManager returns (bytes4, int128) {
        bytes32 poolId = key.toId();
        VolatilityState storage state = volatilityStates[poolId];

        if (state.lastUpdateTimestamp > 0) {
            // Calculate the absolute number of bins crossed since the last swap
            uint24 binsCrossed;
            if (activeBinId > state.lastActiveBinId) {
                binsCrossed = activeBinId - state.lastActiveBinId;
            } else {
                binsCrossed = state.lastActiveBinId - activeBinId;
            }

            // Update EMA: new_ema = alpha * new_value + (1 - alpha) * old_ema
            uint128 newValue = uint128(binsCrossed) * 1e18;
            state.emaVolatility = uint128(
                (uint256(EMA_ALPHA) * uint256(newValue) + uint256(1000 - EMA_ALPHA) * uint256(state.emaVolatility))
                    / 1000
            );

            emit VolatilityUpdated(poolId, state.emaVolatility, binsCrossed);
        }

        state.lastActiveBinId = activeBinId;
        state.lastUpdateTimestamp = uint64(block.timestamp);

        return (IHook.afterSwap.selector, int128(0));
    }
}
