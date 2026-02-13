// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/libraries/BinMath.sol";

/// @dev Wrapper to make library calls external (needed for vm.expectRevert)
contract BinMathWrapper {
    function getPriceFromId(uint24 binId, uint16 binStep) external pure returns (uint256) {
        return BinMath.getPriceFromId(binId, binStep);
    }
    function getIdFromPrice(uint256 price, uint16 binStep) external pure returns (uint24) {
        return BinMath.getIdFromPrice(price, binStep);
    }
    function mulDiv(uint256 a, uint256 b, uint256 d) external pure returns (uint256) {
        return BinMath.mulDiv(a, b, d);
    }
}

contract BinMathTest is Test {
    uint24 constant OFFSET = 8_388_608;
    uint256 constant SCALE = 1 << 128;

    BinMathWrapper wrapper;

    function setUp() public {
        wrapper = new BinMathWrapper();
    }

    // ══════════════════ getBase ══════════════════

    function test_getBase_binStep1() public pure {
        uint256 base = BinMath.getBase(1);
        uint256 expected = SCALE + SCALE / 10_000;
        assertEq(base, expected, "base for binStep=1 should be 1.0001 * SCALE");
    }

    function test_getBase_binStep10() public pure {
        uint256 base = BinMath.getBase(10);
        uint256 expected = SCALE + (10 * SCALE) / 10_000;
        assertEq(base, expected);
    }

    function test_getBase_binStep100() public pure {
        uint256 base = BinMath.getBase(100);
        uint256 expected = SCALE + (100 * SCALE) / 10_000;
        assertEq(base, expected);
    }

    function test_getBase_binStep200() public pure {
        uint256 base = BinMath.getBase(200);
        uint256 expected = SCALE + (200 * SCALE) / 10_000;
        assertEq(base, expected);
    }

    // ══════════════════ power ══════════════════

    function test_power_exponentZero() public pure {
        uint256 base = BinMath.getBase(10);
        uint256 result = BinMath.power(base, 0);
        assertEq(result, SCALE, "base^0 should be 1.0 (SCALE)");
    }

    function test_power_exponentOne() public pure {
        uint256 base = BinMath.getBase(10);
        uint256 result = BinMath.power(base, 1);
        assertEq(result, base, "base^1 should be base");
    }

    function test_power_exponentTwo() public pure {
        uint256 base = BinMath.getBase(100); // 1.01
        uint256 result = BinMath.power(base, 2);
        // 1.01^2 = 1.0201
        uint256 expected = (SCALE * 10201) / 10000;
        assertApproxEqAbs(result, expected, 2, "1.01^2 should be ~1.0201");
    }

    function test_power_largeExponent() public pure {
        // 1.0001^1000 ~ 1.10517
        uint256 base = BinMath.getBase(1);
        uint256 result = BinMath.power(base, 1000);
        assertTrue(result > SCALE, "1.0001^1000 should be > 1.0");
        assertTrue(result < 2 * SCALE, "1.0001^1000 should be < 2.0");
    }

    // ══════════════════ getPriceFromId ══════════════════

    function test_getPriceFromId_atOffset() public pure {
        uint256 price = BinMath.getPriceFromId(OFFSET, 10);
        assertEq(price, SCALE, "Price at OFFSET should be 1.0 (SCALE)");
    }

    function test_getPriceFromId_aboveOffset() public pure {
        uint256 price = BinMath.getPriceFromId(OFFSET + 1, 10);
        uint256 expected = BinMath.getBase(10);
        assertEq(price, expected, "Price at OFFSET+1 should be base");
    }

    function test_getPriceFromId_belowOffset() public pure {
        uint256 price = BinMath.getPriceFromId(OFFSET - 1, 10);
        uint256 base = BinMath.getBase(10);
        uint256 expected = BinMath.mulDiv(SCALE, SCALE, base);
        assertEq(price, expected, "Price at OFFSET-1 should be 1/base");
    }

    function test_getPriceFromId_symmetry() public pure {
        uint16 binStep = 10;
        for (uint24 n = 1; n <= 10; n++) {
            uint256 priceAbove = BinMath.getPriceFromId(OFFSET + n, binStep);
            uint256 priceBelow = BinMath.getPriceFromId(OFFSET - n, binStep);
            uint256 product = BinMath.mulDiv(priceAbove, priceBelow, SCALE);
            assertApproxEqAbs(product, SCALE, 100, "Price symmetry broken");
        }
    }

    function test_getPriceFromId_monotonic() public pure {
        uint16 binStep = 10;
        uint256 prevPrice = BinMath.getPriceFromId(OFFSET - 5, binStep);
        for (uint24 i = OFFSET - 4; i <= OFFSET + 5; i++) {
            uint256 currentPrice = BinMath.getPriceFromId(i, binStep);
            assertTrue(currentPrice > prevPrice, "Prices should be monotonically increasing");
            prevPrice = currentPrice;
        }
    }

    function test_getPriceFromId_invalidBinStep_reverts() public {
        vm.expectRevert("BinMath: INVALID_BIN_STEP");
        wrapper.getPriceFromId(OFFSET, 0);

        vm.expectRevert("BinMath: INVALID_BIN_STEP");
        wrapper.getPriceFromId(OFFSET, 201);
    }

    // ══════════════════ getIdFromPrice ══════════════════

    function test_getIdFromPrice_exactAtOffset() public pure {
        uint24 binId = BinMath.getIdFromPrice(SCALE, 10);
        assertEq(binId, OFFSET, "Price 1.0 should map to OFFSET");
    }

    function test_getIdFromPrice_roundTrip() public pure {
        uint16 binStep = 10;
        for (uint24 n = 0; n <= 20; n++) {
            uint24 originalId = OFFSET + n;
            uint256 price = BinMath.getPriceFromId(originalId, binStep);
            uint24 recovered = BinMath.getIdFromPrice(price, binStep);
            assertEq(recovered, originalId, "Round-trip should recover original bin ID");
        }
    }

    function test_getIdFromPrice_belowOffsetRoundTrip() public pure {
        uint16 binStep = 10;
        for (uint24 n = 1; n <= 10; n++) {
            uint24 originalId = OFFSET - n;
            uint256 price = BinMath.getPriceFromId(originalId, binStep);
            uint24 recovered = BinMath.getIdFromPrice(price, binStep);
            assertEq(recovered, originalId, "Round-trip below offset should work");
        }
    }

    function test_getIdFromPrice_zeroPrice_reverts() public {
        vm.expectRevert("BinMath: ZERO_PRICE");
        wrapper.getIdFromPrice(0, 10);
    }

    // ══════════════════ mulDiv ══════════════════

    function test_mulDiv_basic() public pure {
        assertEq(BinMath.mulDiv(10, 20, 5), 40);
        assertEq(BinMath.mulDiv(SCALE, SCALE, SCALE), SCALE);
    }

    function test_mulDiv_zeroNumerator() public pure {
        assertEq(BinMath.mulDiv(0, SCALE, SCALE), 0);
    }

    function test_mulDiv_divByZero_reverts() public {
        vm.expectRevert("BinMath: DIV_BY_ZERO");
        wrapper.mulDiv(1, 1, 0);
    }

    function test_mulDiv_largeValues() public pure {
        // SCALE * SCALE / SCALE = SCALE
        uint256 result = BinMath.mulDiv(SCALE, SCALE, SCALE);
        assertEq(result, SCALE);
    }

    // ══════════════════ Fuzz Tests ══════════════════

    function testFuzz_getPriceFromId_alwaysPositive(uint24 binId, uint16 binStep) public pure {
        binStep = uint16(bound(binStep, 1, 200));
        binId = uint24(bound(binId, OFFSET - 1000, OFFSET + 1000));

        uint256 price = BinMath.getPriceFromId(binId, binStep);
        assertTrue(price > 0, "Price should always be positive");
    }

    function testFuzz_getBase_withinRange(uint16 binStep) public pure {
        binStep = uint16(bound(binStep, 1, 200));
        uint256 base = BinMath.getBase(binStep);
        assertTrue(base > SCALE, "Base should be > 1.0");
        assertTrue(base <= SCALE + (200 * SCALE) / 10_000, "Base should be <= 1.02");
    }
}
