// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title FeeCalculator
/// @notice Computes swap fees and protocol fee splits.
/// @dev Fee values are in basis points (1 bps = 0.01%).
///      baseFee/dynamicFee: 1 - 10000 bps (0.01% - 100%)
///      protocolFee: 0 - 2500 (0% - 25% of the swap fee)
library FeeCalculator {
    /// @notice Maximum total swap fee: 100% (10000 bps). Practical limit is much lower.
    uint24 constant MAX_FEE = 10_000;

    /// @notice Maximum protocol fee share: 25% of the swap fee.
    uint24 constant MAX_PROTOCOL_FEE = 2_500;

    /// @notice Calculate the fee amount and the amount remaining after fee.
    /// @param amount The input amount before fees.
    /// @param feeBps The fee in basis points.
    /// @return feeAmount The portion taken as fee.
    /// @return amountAfterFee The amount remaining after fee deduction.
    function calculateFee(
        uint128 amount,
        uint24 feeBps
    ) internal pure returns (uint128 feeAmount, uint128 amountAfterFee) {
        require(feeBps <= MAX_FEE, "FeeCalculator: FEE_TOO_HIGH");
        // feeAmount = amount * feeBps / 10000
        // Use uint256 intermediate to prevent overflow
        uint256 fee = (uint256(amount) * uint256(feeBps)) / 10_000;
        feeAmount = uint128(fee);
        amountAfterFee = amount - feeAmount;
    }

    /// @notice Calculate the protocol's share of the fee.
    /// @param feeAmount The total fee amount.
    /// @param protocolFeeBps The protocol fee share in basis points of the fee (0-2500).
    /// @return protocolFee The protocol fee portion.
    function calculateProtocolFee(
        uint128 feeAmount,
        uint24 protocolFeeBps
    ) internal pure returns (uint128 protocolFee) {
        require(protocolFeeBps <= MAX_PROTOCOL_FEE, "FeeCalculator: PROTOCOL_FEE_TOO_HIGH");
        uint256 pFee = (uint256(feeAmount) * uint256(protocolFeeBps)) / 10_000;
        protocolFee = uint128(pFee);
    }
}
