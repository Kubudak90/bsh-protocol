// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BinMath} from "../libraries/BinMath.sol";
import {FixedPoint128} from "../libraries/FixedPoint128.sol";
import {SafeCast} from "../libraries/SafeCast.sol";
import {BinBitmap} from "./BinBitmap.sol";
import {FeeCalculator} from "./FeeCalculator.sol";

/// @title BinEngine
/// @notice Core swap/mint/burn logic for bin-based AMM pools.
/// @dev Implements the Trader Joe Liquidity Book math adapted to BSH's singleton architecture.
///
///      Key concepts:
///      - Each bin has a fixed price: price(binId) = (1 + binStep/10_000) ^ (binId - OFFSET)
///      - Swaps within a single bin are zero-slippage (simple multiply by price).
///      - When a bin is depleted, the swap continues to the next occupied bin via bitmap lookup.
///      - LP tokens are fungible per-bin (ERC-1155 compatible, minted externally by PoolManager).
library BinEngine {
    using BinBitmap for BinBitmap.Bitmap;
    using SafeCast for uint256;
    using SafeCast for int256;

    // ══════════════════ DATA STRUCTURES ══════════════════

    struct PoolState {
        uint24 activeBinId;
        uint24 baseFee;
        uint24 protocolFee;
        bool initialized;
        BinBitmap.Bitmap bitmap;
        mapping(uint24 => Bin) bins;
    }

    struct Bin {
        uint128 reserveX;
        uint128 reserveY;
        uint256 totalSupply;
        uint256 accFeeXPerShare; // Accumulated fee per LP share (128.128 FP) for token X
        uint256 accFeeYPerShare; // Accumulated fee per LP share (128.128 FP) for token Y
    }

    /// @dev Intermediate struct to pass swap iteration state and reduce local variables.
    struct SwapIterState {
        uint24 currentBinId;
        uint128 remainingIn;
        uint256 totalOut;
        uint24 binsCrossed;
    }

    // ══════════════════ CONSTANTS ══════════════════

    /// @notice Maximum bins that can be crossed in a single swap (gas protection)
    uint24 constant MAX_BIN_CROSS = 500;

    /// @notice Minimum liquidity amount to prevent dust
    uint256 constant MINIMUM_LIQUIDITY = 1000;

    // ══════════════════ SWAP ══════════════════

    /// @notice Execute a swap on a pool.
    /// @param pool The pool state storage reference.
    /// @param binStep The bin step for this pool (in basis points).
    /// @param swapForY True = swap X for Y, False = swap Y for X.
    /// @param amountIn The total input amount.
    /// @param feeBps The effective fee in basis points for this swap.
    /// @return amountOut Total output amount.
    /// @return binsCrossed Number of bin boundaries crossed.
    function swap(
        PoolState storage pool,
        uint16 binStep,
        bool swapForY,
        uint128 amountIn,
        uint24 feeBps
    ) internal returns (uint128 amountOut, uint24 binsCrossed) {
        require(amountIn > 0, "BinEngine: ZERO_AMOUNT_IN");

        SwapIterState memory s;
        s.currentBinId = pool.activeBinId;
        s.remainingIn = amountIn;

        while (s.remainingIn > 0 && s.binsCrossed <= MAX_BIN_CROSS) {
            if (swapForY) {
                _swapXForYInBin(pool, s, binStep, feeBps);
            } else {
                _swapYForXInBin(pool, s, binStep, feeBps);
            }
        }

        require(
            s.remainingIn == 0 || s.binsCrossed <= MAX_BIN_CROSS,
            "BinEngine: MAX_BIN_CROSS_EXCEEDED"
        );

        pool.activeBinId = s.currentBinId;
        amountOut = SafeCast.toUint128(s.totalOut);
        binsCrossed = s.binsCrossed;
    }

    /// @dev Process one iteration of X->Y swap in the current bin.
    function _swapXForYInBin(
        PoolState storage pool,
        SwapIterState memory s,
        uint16 binStep,
        uint24 feeBps
    ) private {
        Bin storage bin = pool.bins[s.currentBinId];

        // Skip empty bins
        if (bin.reserveY == 0) {
            _crossBin(pool, s, true);
            return;
        }

        uint256 price = BinMath.getPriceFromId(s.currentBinId, binStep);

        // maxXIn = how much X to deplete the entire Y reserve
        uint256 maxXIn = FixedPoint128.divAmount(bin.reserveY, price) + 1;

        // Determine consumable amount
        uint128 consumableIn = s.remainingIn;
        if (uint256(consumableIn) > maxXIn) {
            consumableIn = SafeCast.toUint128(maxXIn);
        }

        // Deduct fee
        (uint128 feeAmt, uint128 afterFee) = FeeCalculator.calculateFee(consumableIn, feeBps);

        // Calculate output
        uint256 binOut = FixedPoint128.mulAmount(afterFee, price);
        if (binOut > uint256(bin.reserveY)) {
            binOut = uint256(bin.reserveY);
        }

        // Update reserves
        bin.reserveX += consumableIn;
        bin.reserveY -= uint128(binOut);

        // Accumulate fees
        if (bin.totalSupply > 0 && feeAmt > 0) {
            bin.accFeeXPerShare += BinMath.mulDiv(uint256(feeAmt), FixedPoint128.Q128, bin.totalSupply);
        }

        s.totalOut += binOut;
        s.remainingIn -= consumableIn;

        // If bin depleted, cross to next
        if (bin.reserveY == 0 && s.remainingIn > 0) {
            _crossBin(pool, s, true);
        }
    }

    /// @dev Process one iteration of Y->X swap in the current bin.
    function _swapYForXInBin(
        PoolState storage pool,
        SwapIterState memory s,
        uint16 binStep,
        uint24 feeBps
    ) private {
        Bin storage bin = pool.bins[s.currentBinId];

        // Skip empty bins
        if (bin.reserveX == 0) {
            _crossBin(pool, s, false);
            return;
        }

        uint256 price = BinMath.getPriceFromId(s.currentBinId, binStep);

        // maxYIn = how much Y to deplete the entire X reserve
        uint256 maxYIn = FixedPoint128.mulAmount(bin.reserveX, price) + 1;

        uint128 consumableIn = s.remainingIn;
        if (uint256(consumableIn) > maxYIn) {
            consumableIn = SafeCast.toUint128(maxYIn);
        }

        (uint128 feeAmt, uint128 afterFee) = FeeCalculator.calculateFee(consumableIn, feeBps);

        // Output: Y / price = X
        uint256 binOut = FixedPoint128.divAmount(afterFee, price);
        if (binOut > uint256(bin.reserveX)) {
            binOut = uint256(bin.reserveX);
        }

        bin.reserveY += consumableIn;
        bin.reserveX -= uint128(binOut);

        if (bin.totalSupply > 0 && feeAmt > 0) {
            bin.accFeeYPerShare += BinMath.mulDiv(uint256(feeAmt), FixedPoint128.Q128, bin.totalSupply);
        }

        s.totalOut += binOut;
        s.remainingIn -= consumableIn;

        if (bin.reserveX == 0 && s.remainingIn > 0) {
            _crossBin(pool, s, false);
        }
    }

    /// @dev Move to the next occupied bin during a swap.
    ///      swapForY (X->Y): selling X pushes price down -> search left (lower bins).
    ///      !swapForY (Y->X): selling Y pushes price up -> search right (higher bins).
    function _crossBin(
        PoolState storage pool,
        SwapIterState memory s,
        bool swapForY
    ) private view {
        bool searchRight = !swapForY;
        (uint24 nextBin, bool found) = pool.bitmap.findNextBin(s.currentBinId, searchRight);
        require(found, "BinEngine: NO_LIQUIDITY");
        s.currentBinId = nextBin;
        s.binsCrossed++;
    }

    // ══════════════════ MINT ══════════════════

    /// @notice Add liquidity to specific bins in a pool.
    /// @dev For each bin:
    ///      - If binId < activeBinId: Only Y token is required (buy-side).
    ///      - If binId == activeBinId: Both X and Y are required.
    ///      - If binId > activeBinId: Only X token is required (sell-side).
    ///
    /// @param pool The pool state.
    /// @param binStep The bin step for this pool.
    /// @param binIds Array of bin IDs to add liquidity to.
    /// @param amounts Array of LP token amounts to mint for each bin.
    /// @return amountX Total X tokens required.
    /// @return amountY Total Y tokens required.
    function mint(
        PoolState storage pool,
        uint16 binStep,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) internal returns (uint128 amountX, uint128 amountY) {
        require(binIds.length == amounts.length, "BinEngine: LENGTH_MISMATCH");
        require(binIds.length > 0, "BinEngine: EMPTY_ARRAYS");

        uint24 activeBin = pool.activeBinId;
        uint256 totalX;
        uint256 totalY;

        for (uint256 i = 0; i < binIds.length; i++) {
            (uint256 xReq, uint256 yReq) = _mintSingleBin(
                pool, binStep, binIds[i], amounts[i], activeBin
            );
            totalX += xReq;
            totalY += yReq;
        }

        amountX = SafeCast.toUint128(totalX);
        amountY = SafeCast.toUint128(totalY);
    }

    /// @dev Mint LP tokens for a single bin. Returns required X and Y deposits.
    function _mintSingleBin(
        PoolState storage pool,
        uint16 binStep,
        uint24 binId,
        uint256 mintAmount,
        uint24 activeBin
    ) private returns (uint256 xRequired, uint256 yRequired) {
        require(mintAmount > 0, "BinEngine: ZERO_MINT_AMOUNT");

        Bin storage bin = pool.bins[binId];

        if (bin.totalSupply == 0) {
            require(mintAmount >= MINIMUM_LIQUIDITY, "BinEngine: BELOW_MINIMUM_LIQUIDITY");
            (xRequired, yRequired) = _firstMint(binStep, binId, mintAmount, activeBin);
        } else {
            // Proportional deposit based on existing reserves
            xRequired = BinMath.mulDiv(mintAmount, uint256(bin.reserveX), bin.totalSupply);
            yRequired = BinMath.mulDiv(mintAmount, uint256(bin.reserveY), bin.totalSupply);
        }

        bin.reserveX += SafeCast.toUint128(xRequired);
        bin.reserveY += SafeCast.toUint128(yRequired);
        bin.totalSupply += mintAmount;

        if (!pool.bitmap.isSet(binId)) {
            pool.bitmap.set(binId);
        }
    }

    /// @dev Calculate required amounts for the first liquidity deposit into a bin.
    function _firstMint(
        uint16 binStep,
        uint24 binId,
        uint256 mintAmount,
        uint24 activeBin
    ) private pure returns (uint256 xRequired, uint256 yRequired) {
        if (binId > activeBin) {
            // Above active bin: only X token (sell-side)
            xRequired = mintAmount;
        } else if (binId < activeBin) {
            // Below active bin: only Y token (buy-side)
            yRequired = mintAmount;
        } else {
            // Active bin: split based on price
            uint256 price = BinMath.getPriceFromId(binId, binStep);
            yRequired = mintAmount / 2;
            xRequired = FixedPoint128.divAmount(SafeCast.toUint128(yRequired), price);
            if (xRequired == 0 && yRequired > 0) xRequired = 1;
        }
    }

    // ══════════════════ BURN ══════════════════

    /// @notice Remove liquidity from specific bins in a pool.
    /// @dev Burns LP tokens and returns proportional X and Y reserves.
    /// @param pool The pool state.
    /// @param binIds Array of bin IDs to remove liquidity from.
    /// @param amounts Array of LP token amounts to burn for each bin.
    /// @return amountX Total X tokens to return.
    /// @return amountY Total Y tokens to return.
    function burn(
        PoolState storage pool,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) internal returns (uint128 amountX, uint128 amountY) {
        require(binIds.length == amounts.length, "BinEngine: LENGTH_MISMATCH");
        require(binIds.length > 0, "BinEngine: EMPTY_ARRAYS");

        uint256 totalX;
        uint256 totalY;

        for (uint256 i = 0; i < binIds.length; i++) {
            (uint256 xRet, uint256 yRet) = _burnSingleBin(pool, binIds[i], amounts[i]);
            totalX += xRet;
            totalY += yRet;
        }

        amountX = SafeCast.toUint128(totalX);
        amountY = SafeCast.toUint128(totalY);
    }

    /// @dev Burn LP tokens for a single bin. Returns proportional X and Y.
    function _burnSingleBin(
        PoolState storage pool,
        uint24 binId,
        uint256 burnAmount
    ) private returns (uint256 xReturn, uint256 yReturn) {
        require(burnAmount > 0, "BinEngine: ZERO_BURN_AMOUNT");

        Bin storage bin = pool.bins[binId];
        require(bin.totalSupply >= burnAmount, "BinEngine: INSUFFICIENT_LIQUIDITY");

        xReturn = BinMath.mulDiv(burnAmount, uint256(bin.reserveX), bin.totalSupply);
        yReturn = BinMath.mulDiv(burnAmount, uint256(bin.reserveY), bin.totalSupply);

        bin.reserveX -= SafeCast.toUint128(xReturn);
        bin.reserveY -= SafeCast.toUint128(yReturn);
        bin.totalSupply -= burnAmount;

        if (bin.totalSupply == 0 && bin.reserveX == 0 && bin.reserveY == 0) {
            pool.bitmap.unset(binId);
        }
    }
}
