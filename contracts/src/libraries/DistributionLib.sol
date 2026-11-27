// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title DistributionLib
/// @notice Computes liquidity distribution across bins for LP strategies.
library DistributionLib {
    enum Strategy { Spot, Uniform, Curve, BidAsk }

    struct Distribution {
        uint24[] binIds;
        uint256[] ratios; // Q128.128 fixed point, sum ≈ 2^128
    }

    uint256 constant Q128 = 1 << 128;

    error InvalidStrategy();
    error InvalidBinCount();

    /// @notice Compute bin distribution for a given strategy.
    function compute(
        Strategy strategy,
        uint24 activeBinId,
        uint256 /*totalAmount*/,
        uint256 binCount
    ) internal pure returns (Distribution memory dist) {
        if (strategy == Strategy.Spot) {
            return _spot(activeBinId);
        } else if (strategy == Strategy.Uniform) {
            return _uniform(activeBinId, binCount);
        } else if (strategy == Strategy.Curve) {
            return _curve(activeBinId, binCount);
        } else if (strategy == Strategy.BidAsk) {
            return _bidAsk(activeBinId, binCount);
        }
        revert InvalidStrategy();
    }

    function _spot(uint24 activeBinId)
        internal pure returns (Distribution memory dist)
    {
        dist.binIds = new uint24[](1);
        dist.ratios = new uint256[](1);
        dist.binIds[0] = activeBinId;
        dist.ratios[0] = Q128; // 100%
    }

    function _uniform(uint24 activeBinId, uint256 binCount)
        internal pure returns (Distribution memory dist)
    {
        if (binCount == 0 || binCount > 50) revert InvalidBinCount();
        dist.binIds = new uint24[](binCount);
        dist.ratios = new uint256[](binCount);

        uint256 half = binCount / 2;
        uint256 ratio = Q128 / binCount;

        for (uint256 i = 0; i < binCount; i++) {
            dist.binIds[i] = activeBinId - uint24(half) + uint24(i);
            dist.ratios[i] = ratio;
        }
    }

    function _curve(uint24 activeBinId, uint256 binCount)
        internal pure returns (Distribution memory dist)
    {
        if (binCount == 0 || binCount > 50) revert InvalidBinCount();
        dist.binIds = new uint24[](binCount);
        dist.ratios = new uint256[](binCount);

        uint256 half = binCount / 2;
        uint256 sum = 0;

        for (uint256 i = 0; i < binCount; i++) {
            dist.binIds[i] = activeBinId - uint24(half) + uint24(i);
            // Gaussian-like weights: peak at center
            int256 distFromCenter = int256(i) - int256(half);
            uint256 weight = uint256(10000 - (distFromCenter * distFromCenter * 10000) / int256(half * half));
            if (weight < 1) weight = 1;
            dist.ratios[i] = weight;
            sum += weight;
        }

        // Normalize to Q128
        for (uint256 i = 0; i < binCount; i++) {
            dist.ratios[i] = (dist.ratios[i] * Q128) / sum;
        }
    }

    function _bidAsk(uint24 activeBinId, uint256 binCount)
        internal pure returns (Distribution memory dist)
    {
        if (binCount == 0 || binCount > 50) revert InvalidBinCount();
        dist.binIds = new uint24[](binCount);
        dist.ratios = new uint256[](binCount);

        uint256 half = binCount / 2;
        uint256 sum = 0;

        for (uint256 i = 0; i < binCount; i++) {
            dist.binIds[i] = activeBinId - uint24(half) + uint24(i);
            // Higher weights at edges (bid-ask spread)
            uint256 distFromCenter = i > half ? i - half : half - i;
            uint256 weight = 1 + distFromCenter * distFromCenter;
            dist.ratios[i] = weight;
            sum += weight;
        }

        for (uint256 i = 0; i < binCount; i++) {
            dist.ratios[i] = (dist.ratios[i] * Q128) / sum;
        }
    }
}
