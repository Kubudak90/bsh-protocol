// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/core/FeeCalculator.sol";

/// @dev Wrapper for external calls (needed for vm.expectRevert on library functions)
contract FeeCalcWrapper {
    function calculateFee(uint128 amount, uint24 feeBps)
        external pure returns (uint128 feeAmount, uint128 amountAfterFee)
    {
        return FeeCalculator.calculateFee(amount, feeBps);
    }
    function calculateProtocolFee(uint128 feeAmount, uint24 protocolFeeBps)
        external pure returns (uint128 protocolFee)
    {
        return FeeCalculator.calculateProtocolFee(feeAmount, protocolFeeBps);
    }
}

contract FeeCalculatorTest is Test {
    FeeCalcWrapper wrapper;

    function setUp() public {
        wrapper = new FeeCalcWrapper();
    }

    // ══════════════════ calculateFee ══════════════════

    function test_calculateFee_basic() public pure {
        (uint128 fee, uint128 afterFee) = FeeCalculator.calculateFee(10000, 30);
        assertEq(fee, 30, "Fee should be 30 (0.3% of 10000)");
        assertEq(afterFee, 9970, "After fee should be 9970");
    }

    function test_calculateFee_zeroBps() public pure {
        (uint128 fee, uint128 afterFee) = FeeCalculator.calculateFee(10000, 0);
        assertEq(fee, 0);
        assertEq(afterFee, 10000);
    }

    function test_calculateFee_maxBps() public pure {
        (uint128 fee, uint128 afterFee) = FeeCalculator.calculateFee(10000, 10000);
        assertEq(fee, 10000);
        assertEq(afterFee, 0);
    }

    function test_calculateFee_smallAmount() public pure {
        (uint128 fee, uint128 afterFee) = FeeCalculator.calculateFee(10, 30);
        assertEq(fee, 0, "Fee rounds down for small amounts");
        assertEq(afterFee, 10);
    }

    function test_calculateFee_overMaxBps_reverts() public {
        vm.expectRevert("FeeCalculator: FEE_TOO_HIGH");
        wrapper.calculateFee(10000, 10001);
    }

    function test_calculateFee_feeAndAfterFee_sumToAmount() public pure {
        uint128 amount = 123456789;
        uint24 feeBps = 50;
        (uint128 fee, uint128 afterFee) = FeeCalculator.calculateFee(amount, feeBps);
        assertEq(fee + afterFee, amount, "Fee + afterFee should equal original amount");
    }

    // ══════════════════ calculateProtocolFee ══════════════════

    function test_calculateProtocolFee_basic() public pure {
        uint128 pFee = FeeCalculator.calculateProtocolFee(1000, 1000);
        assertEq(pFee, 100, "Protocol fee should be 10% of 1000");
    }

    function test_calculateProtocolFee_zero() public pure {
        uint128 pFee = FeeCalculator.calculateProtocolFee(1000, 0);
        assertEq(pFee, 0);
    }

    function test_calculateProtocolFee_max() public pure {
        uint128 pFee = FeeCalculator.calculateProtocolFee(10000, 2500);
        assertEq(pFee, 2500, "25% of 10000 = 2500");
    }

    function test_calculateProtocolFee_overMax_reverts() public {
        vm.expectRevert("FeeCalculator: PROTOCOL_FEE_TOO_HIGH");
        wrapper.calculateProtocolFee(10000, 2501);
    }

    // ══════════════════ FUZZ TESTS ══════════════════

    function testFuzz_calculateFee_sumInvariant(uint128 amount, uint24 feeBps) public pure {
        feeBps = uint24(bound(feeBps, 0, 10000));
        amount = uint128(bound(amount, 0, type(uint128).max / 10001));

        (uint128 fee, uint128 afterFee) = FeeCalculator.calculateFee(amount, feeBps);
        assertEq(fee + afterFee, amount, "Fee + afterFee must equal amount");
    }

    function testFuzz_calculateFee_feeLessThanOrEqualAmount(uint128 amount, uint24 feeBps) public pure {
        feeBps = uint24(bound(feeBps, 0, 10000));
        amount = uint128(bound(amount, 0, type(uint128).max / 10001));

        (uint128 fee, ) = FeeCalculator.calculateFee(amount, feeBps);
        assertTrue(fee <= amount, "Fee should not exceed amount");
    }

    function testFuzz_calculateProtocolFee_lessThanOrEqualFee(uint128 feeAmount, uint24 protocolFeeBps) public pure {
        protocolFeeBps = uint24(bound(protocolFeeBps, 0, 2500));
        feeAmount = uint128(bound(feeAmount, 0, type(uint128).max / 2501));

        uint128 pFee = FeeCalculator.calculateProtocolFee(feeAmount, protocolFeeBps);
        assertTrue(pFee <= feeAmount, "Protocol fee should not exceed total fee");
    }
}
