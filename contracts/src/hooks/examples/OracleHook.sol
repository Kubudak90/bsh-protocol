// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BaseHook} from "../BaseHook.sol";
import {IHook} from "../../interfaces/IHook.sol";
import {IPoolManager} from "../../interfaces/IPoolManager.sol";
import {PoolKey} from "../../interfaces/Types.sol";
import {PoolKeyLib} from "../../libraries/PoolKeyLib.sol";
import {BinMath} from "../../libraries/BinMath.sol";

/// @title OracleHook
/// @notice TWAP (Time-Weighted Average Price) oracle for any BSH Protocol pool.
/// @dev Tier 0 hook (view/analytics only). Records price observations in a circular
///      buffer after every swap and bin cross, enabling efficient on-chain TWAP queries.
///      Inspired by Uniswap v3's cumulative price oracle pattern.
contract OracleHook is BaseHook {
    using PoolKeyLib for PoolKey;

    // ═══════════════════ DATA STRUCTURES ═══════════════════

    /// @notice A single price observation recorded at a point in time.
    /// @param blockTimestamp The block timestamp when this observation was recorded (truncated to uint32).
    /// @param activeBinId The active bin ID at the time of observation.
    /// @param cumulativeBinId The cumulative sum of (binId * timeElapsed) since the first observation.
    struct Observation {
        uint32 blockTimestamp;
        uint24 activeBinId;
        uint256 cumulativeBinId;
    }

    /// @notice Circular buffer of observations per pool.
    /// @dev 65535 slots allow approximately 18 hours of history at 1 block/second.
    uint16 public constant MAX_OBSERVATIONS = 65535;

    /// @notice Per-pool oracle state containing the circular observation buffer.
    /// @param index The current write index in the circular buffer.
    /// @param cardinality The number of populated observations (up to MAX_OBSERVATIONS).
    /// @param observations Fixed-size array of observations forming the circular buffer.
    struct OracleState {
        uint16 index;
        uint16 cardinality;
        Observation[65535] observations;
    }

    /// @notice Oracle state for each pool, keyed by pool ID.
    mapping(bytes32 poolId => OracleState) public oracleStates;

    // ═══════════════════ EVENTS ═══════════════════

    /// @notice Emitted when a new observation is written.
    /// @param poolId The pool the observation belongs to.
    /// @param activeBinId The bin ID recorded.
    /// @param timestamp The block timestamp of the observation.
    event ObservationWritten(bytes32 indexed poolId, uint24 activeBinId, uint32 timestamp);

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    /// @param _poolManager The BSH Protocol PoolManager singleton.
    constructor(IPoolManager _poolManager) BaseHook(_poolManager) {}

    // ═══════════════════ HOOK CALLBACKS ═══════════════════

    /// @notice Record an observation after each swap.
    /// @dev Only writes one observation per block to avoid redundant storage writes.
    function afterSwap(
        address, /* sender */
        PoolKey calldata key,
        bool, /* swapForY */
        uint128, /* amountIn */
        uint128, /* amountOut */
        uint24 activeBinId
    ) external override onlyPoolManager returns (bytes4, int128) {
        _writeObservation(key.toId(), activeBinId);
        return (IHook.afterSwap.selector, int128(0));
    }

    /// @notice Record an observation on bin cross for more granular price tracking.
    /// @dev Captures intermediate price points when a swap crosses multiple bins.
    function onBinCross(
        PoolKey calldata key,
        uint24, /* fromBinId */
        uint24 toBinId,
        bool /* direction */
    ) external override onlyPoolManager returns (bytes4) {
        _writeObservation(key.toId(), toBinId);
        return IHook.onBinCross.selector;
    }

    // ═══════════════════ ORACLE QUERY FUNCTIONS ═══════════════════

    /// @notice Get the TWAP bin ID over a given period.
    /// @dev Uses the cumulative bin ID pattern: TWAP = (cumNow - cumThen) / elapsed.
    ///      If `secondsAgo` exceeds available history, the oldest observation is used.
    /// @param poolId The pool to query.
    /// @param secondsAgo How many seconds back to calculate the TWAP from.
    /// @return twapBinId The time-weighted average bin ID over the requested period.
    function consult(bytes32 poolId, uint32 secondsAgo) external view returns (uint24 twapBinId) {
        require(secondsAgo > 0, "OracleHook: ZERO_SECONDS");

        OracleState storage state = oracleStates[poolId];
        require(state.cardinality > 0, "OracleHook: NO_OBSERVATIONS");

        Observation memory latest = state.observations[state.index];

        // If the requested window exceeds our history, clamp to the oldest observation
        Observation memory oldest = _getOldestObservation(state);
        Observation memory baseObs;

        // Guard against underflow: if secondsAgo >= latest timestamp, use oldest
        if (secondsAgo >= latest.blockTimestamp) {
            baseObs = oldest;
        } else {
            uint32 targetTimestamp = latest.blockTimestamp - secondsAgo;
            if (targetTimestamp <= oldest.blockTimestamp) {
                // Requested window extends beyond available history
                baseObs = oldest;
            } else {
                // Find the observation at or before targetTimestamp via binary search
                baseObs = _getSurroundingObservation(state, targetTimestamp);
            }
        }

        // TWAP = (cumBinId_now - cumBinId_then) / timeElapsed
        uint256 delta = latest.cumulativeBinId - baseObs.cumulativeBinId;
        uint32 elapsed = latest.blockTimestamp - baseObs.blockTimestamp;

        if (elapsed == 0) return latest.activeBinId;

        twapBinId = uint24(delta / elapsed);
    }

    /// @notice Get the TWAP as a 128.128 fixed-point price.
    /// @dev Combines consult() with BinMath.getPriceFromId() for direct price output.
    /// @param poolId The pool to query.
    /// @param binStep The bin step of the pool (needed for price calculation).
    /// @param secondsAgo How many seconds back to calculate the TWAP from.
    /// @return twapPrice The time-weighted average price in 128.128 fixed-point format.
    function consultPrice(
        bytes32 poolId,
        uint16 binStep,
        uint32 secondsAgo
    ) external view returns (uint256 twapPrice) {
        uint24 twapBinId = this.consult(poolId, secondsAgo);
        return BinMath.getPriceFromId(twapBinId, binStep);
    }

    /// @notice Get the most recent observation for a pool.
    /// @param poolId The pool to query.
    /// @return The latest Observation struct.
    function getLatestObservation(bytes32 poolId) external view returns (Observation memory) {
        OracleState storage state = oracleStates[poolId];
        require(state.cardinality > 0, "OracleHook: NO_OBSERVATIONS");
        return state.observations[state.index];
    }

    /// @notice Get the current cardinality (number of populated observations) for a pool.
    /// @param poolId The pool to query.
    /// @return The number of observations stored.
    function getCardinality(bytes32 poolId) external view returns (uint16) {
        return oracleStates[poolId].cardinality;
    }

    // ═══════════════════ INTERNAL FUNCTIONS ═══════════════════

    /// @dev Write a new observation to the circular buffer.
    ///      Skips writing if an observation already exists in the current block
    ///      to avoid redundant storage writes.
    /// @param poolId The pool to write the observation for.
    /// @param activeBinId The current active bin ID to record.
    function _writeObservation(bytes32 poolId, uint24 activeBinId) internal {
        OracleState storage state = oracleStates[poolId];

        Observation memory last;
        uint256 cumulative;

        if (state.cardinality > 0) {
            last = state.observations[state.index];

            // Don't write a duplicate observation in the same block
            if (last.blockTimestamp == uint32(block.timestamp)) return;

            // Accumulate: cumulative += lastBinId * timeElapsed
            uint32 elapsed = uint32(block.timestamp) - last.blockTimestamp;
            cumulative = last.cumulativeBinId + uint256(last.activeBinId) * elapsed;
        }

        // Write next observation in the circular buffer
        uint16 nextIndex = (state.index + 1) % MAX_OBSERVATIONS;
        state.observations[nextIndex] = Observation({
            blockTimestamp: uint32(block.timestamp),
            activeBinId: activeBinId,
            cumulativeBinId: cumulative
        });

        state.index = nextIndex;
        if (state.cardinality < MAX_OBSERVATIONS) {
            state.cardinality++;
        }

        emit ObservationWritten(poolId, activeBinId, uint32(block.timestamp));
    }

    /// @dev Get the oldest observation in the circular buffer.
    /// @param state The oracle state to search.
    /// @return The oldest observation.
    function _getOldestObservation(OracleState storage state) internal view returns (Observation memory) {
        if (state.cardinality < MAX_OBSERVATIONS) {
            // Buffer not yet full. The first observation was written at physical index 1
            // (since _writeObservation increments index 0 -> 1 on the first write).
            // Use uint32 for intermediate arithmetic to avoid uint16 overflow.
            uint32 idx = uint32(state.index);
            uint32 card = uint32(state.cardinality);
            uint32 max = uint32(MAX_OBSERVATIONS);
            uint16 oldestIndex = uint16((idx + max - card + 1) % max);
            return state.observations[oldestIndex];
        } else {
            // Buffer is full: oldest is one past current index
            uint16 oldestIndex = (state.index + 1) % MAX_OBSERVATIONS;
            return state.observations[oldestIndex];
        }
    }

    /// @dev Binary search through the circular buffer to find the observation
    ///      at or just before the target timestamp.
    /// @param state The oracle state containing the circular buffer.
    /// @param targetTimestamp The timestamp to search for.
    /// @return The observation at or just before targetTimestamp.
    function _getSurroundingObservation(
        OracleState storage state,
        uint32 targetTimestamp
    ) internal view returns (Observation memory) {
        uint32 cardinality = uint32(state.cardinality);
        uint32 currentIndex = uint32(state.index);
        uint32 max = uint32(MAX_OBSERVATIONS);

        // Binary search over the logical observation array.
        // Logical index 0 = oldest, logical index (cardinality - 1) = newest.
        // Physical index for logical i = (oldestPhysical + i) % MAX_OBSERVATIONS.

        uint32 oldestPhysical;
        if (cardinality < max) {
            oldestPhysical = (currentIndex + max - cardinality + 1) % max;
        } else {
            oldestPhysical = (currentIndex + 1) % max;
        }

        uint32 lo = 0;
        uint32 hi = cardinality - 1;

        // We want the largest logical index whose timestamp <= targetTimestamp
        while (lo < hi) {
            uint32 mid = lo + (hi - lo + 1) / 2; // Ceil division to avoid infinite loop
            uint16 physicalMid = uint16((oldestPhysical + mid) % max);
            Observation memory obs = state.observations[physicalMid];

            if (obs.blockTimestamp <= targetTimestamp) {
                lo = mid;
            } else {
                hi = mid - 1;
            }
        }

        uint16 physicalResult = uint16((oldestPhysical + lo) % max);
        return state.observations[physicalResult];
    }
}
