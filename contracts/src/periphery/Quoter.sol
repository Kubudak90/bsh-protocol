// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPoolManager} from "../interfaces/IPoolManager.sol";
import {PoolKey} from "../interfaces/Types.sol";
import {PoolKeyLib} from "../libraries/PoolKeyLib.sol";
import {BinMath} from "../libraries/BinMath.sol";
import {FixedPoint128} from "../libraries/FixedPoint128.sol";
import {FeeCalculator} from "../core/FeeCalculator.sol";
import {SafeCast} from "../libraries/SafeCast.sol";

/// @title Quoter
/// @notice Off-chain swap simulation using view functions.
/// @dev Reads pool state from the PoolManager and simulates swaps/mints
///      without modifying state. Used by frontends and routing engines.
contract Quoter {
    using PoolKeyLib for PoolKey;

    /// @notice The PoolManager singleton to read state from.
    IPoolManager public immutable poolManager;

    /// @dev Intermediate struct to avoid stack-too-deep in quoteSwap.
    struct QuoteSwapState {
        bytes32 poolId;
        uint24 activeBinId;
        uint24 baseFee;
        uint128 remainingIn;
        uint24 currentBinId;
        uint256 totalOut;
        uint24 binsCrossed;
        uint128 totalFee;
    }

    constructor(IPoolManager _poolManager) {
        poolManager = _poolManager;
    }

    // ═══════════════════ SWAP QUOTE ═══════════════════

    /// @notice Simulate a swap and return the expected output.
    /// @param key The pool key.
    /// @param swapForY True if swapping X for Y, false otherwise.
    /// @param amountIn The input amount to simulate.
    /// @return amountOut The expected output amount.
    /// @return binsCrossed The number of bins that would be crossed.
    /// @return totalFee The total fee that would be charged.
    function quoteSwap(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn
    ) external view returns (uint128 amountOut, uint24 binsCrossed, uint128 totalFee) {
        require(amountIn > 0, "Quoter: ZERO_AMOUNT");

        QuoteSwapState memory s;
        s.poolId = PoolKey(key.tokenX, key.tokenY, key.binStep, key.hook).toId();

        {
            bool initialized;
            (s.activeBinId, s.baseFee, , initialized) = poolManager.getPool(s.poolId);
            require(initialized, "Quoter: POOL_NOT_INITIALIZED");
        }

        s.remainingIn = amountIn;
        s.currentBinId = s.activeBinId;

        while (s.remainingIn > 0 && s.binsCrossed <= 500) {
            if (swapForY) {
                _quoteSwapXForYStep(s, key.binStep);
            } else {
                _quoteSwapYForXStep(s, key.binStep);
            }
        }

        amountOut = SafeCast.toUint128(s.totalOut);
        binsCrossed = s.binsCrossed;
        totalFee = s.totalFee;
    }

    // ═══════════════════ MINT QUOTE ═══════════════════

    /// @notice Simulate a mint and return the required token amounts.
    /// @param key The pool key.
    /// @param binIds Array of bin IDs to add liquidity to.
    /// @param amounts Array of LP token amounts per bin.
    /// @return requiredX Total X tokens required.
    /// @return requiredY Total Y tokens required.
    function quoteMint(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) external view returns (uint128 requiredX, uint128 requiredY) {
        require(binIds.length == amounts.length, "Quoter: LENGTH_MISMATCH");
        require(binIds.length > 0, "Quoter: EMPTY_ARRAYS");

        bytes32 poolId = PoolKey(key.tokenX, key.tokenY, key.binStep, key.hook).toId();
        uint24 activeBinId;
        {
            bool initialized;
            (activeBinId, , , initialized) = poolManager.getPool(poolId);
            require(initialized, "Quoter: POOL_NOT_INITIALIZED");
        }

        uint256 totalX;
        uint256 totalY;

        for (uint256 i = 0; i < binIds.length; i++) {
            (uint256 xReq, uint256 yReq) = _quoteSingleBinMint(
                poolId, key.binStep, binIds[i], amounts[i], activeBinId
            );
            totalX += xReq;
            totalY += yReq;
        }

        requiredX = SafeCast.toUint128(totalX);
        requiredY = SafeCast.toUint128(totalY);
    }

    // ═══════════════════ INTERNAL: Swap Step Helpers ═══════════════════

    /// @dev Simulate one step of X -> Y swap in the current bin.
    function _quoteSwapXForYStep(QuoteSwapState memory s, uint16 binStep) internal view {
        (, uint128 rY, ) = poolManager.getBin(s.poolId, s.currentBinId);

        if (rY == 0) {
            _advanceBin(s, false);
            return;
        }

        uint256 price = BinMath.getPriceFromId(s.currentBinId, binStep);
        uint256 maxXIn = FixedPoint128.divAmount(rY, price) + 1;

        uint128 consumableIn = s.remainingIn;
        if (uint256(consumableIn) > maxXIn) {
            consumableIn = SafeCast.toUint128(maxXIn);
        }

        (uint128 feeAmt, uint128 afterFee) = FeeCalculator.calculateFee(consumableIn, s.baseFee);
        s.totalFee += feeAmt;

        uint256 binOut = FixedPoint128.mulAmount(afterFee, price);
        if (binOut > uint256(rY)) binOut = uint256(rY);

        s.totalOut += binOut;
        s.remainingIn -= consumableIn;

        if (rY - uint128(binOut) == 0 && s.remainingIn > 0) {
            _advanceBin(s, false);
        }
    }

    /// @dev Simulate one step of Y -> X swap in the current bin.
    function _quoteSwapYForXStep(QuoteSwapState memory s, uint16 binStep) internal view {
        (uint128 rX, , ) = poolManager.getBin(s.poolId, s.currentBinId);

        if (rX == 0) {
            _advanceBin(s, true);
            return;
        }

        uint256 price = BinMath.getPriceFromId(s.currentBinId, binStep);
        uint256 maxYIn = FixedPoint128.mulAmount(rX, price) + 1;

        uint128 consumableIn = s.remainingIn;
        if (uint256(consumableIn) > maxYIn) {
            consumableIn = SafeCast.toUint128(maxYIn);
        }

        (uint128 feeAmt, uint128 afterFee) = FeeCalculator.calculateFee(consumableIn, s.baseFee);
        s.totalFee += feeAmt;

        uint256 binOut = FixedPoint128.divAmount(afterFee, price);
        if (binOut > uint256(rX)) binOut = uint256(rX);

        s.totalOut += binOut;
        s.remainingIn -= consumableIn;

        if (rX - uint128(binOut) == 0 && s.remainingIn > 0) {
            _advanceBin(s, true);
        }
    }

    /// @dev Advance to the next occupied bin (linear scan).
    function _advanceBin(QuoteSwapState memory s, bool searchRight) internal view {
        s.binsCrossed++;
        for (uint256 i = 1; i <= 100; i++) {
            uint24 nextBin;
            if (searchRight) {
                if (uint256(s.currentBinId) + i > type(uint24).max) break;
                nextBin = uint24(uint256(s.currentBinId) + i);
            } else {
                if (s.currentBinId < i) break;
                nextBin = uint24(uint256(s.currentBinId) - i);
            }

            (uint128 rX, uint128 rY, ) = poolManager.getBin(s.poolId, nextBin);
            if (rX > 0 || rY > 0) {
                s.currentBinId = nextBin;
                return;
            }
        }
        // No more liquidity found: set remainingIn to 0 to break the loop
        s.remainingIn = 0;
    }

    // ═══════════════════ INTERNAL: Mint Quote Helper ═══════════════════

    /// @dev Quote required amounts for a single bin mint.
    function _quoteSingleBinMint(
        bytes32 poolId,
        uint16 binStep,
        uint24 binId,
        uint256 mintAmount,
        uint24 activeBin
    ) internal view returns (uint256 xRequired, uint256 yRequired) {
        (uint128 reserveX, uint128 reserveY, uint256 totalSupply) = poolManager.getBin(poolId, binId);

        if (totalSupply == 0) {
            if (binId > activeBin) {
                xRequired = mintAmount;
            } else if (binId < activeBin) {
                yRequired = mintAmount;
            } else {
                uint256 price = BinMath.getPriceFromId(binId, binStep);
                yRequired = mintAmount / 2;
                xRequired = FixedPoint128.divAmount(SafeCast.toUint128(yRequired), price);
                if (xRequired == 0 && yRequired > 0) xRequired = 1;
            }
        } else {
            xRequired = BinMath.mulDiv(mintAmount, uint256(reserveX), totalSupply);
            yRequired = BinMath.mulDiv(mintAmount, uint256(reserveY), totalSupply);
        }
    }
}
