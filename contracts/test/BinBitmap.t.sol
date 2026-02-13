// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/core/BinBitmap.sol";

/// @dev Wrapper contract to expose BinBitmap library functions against storage.
contract BinBitmapWrapper {
    using BinBitmap for BinBitmap.Bitmap;

    BinBitmap.Bitmap internal bitmap;

    function set(uint24 binId) external {
        bitmap.set(binId);
    }

    function unset(uint24 binId) external {
        bitmap.unset(binId);
    }

    function isSet(uint24 binId) external view returns (bool) {
        return bitmap.isSet(binId);
    }

    function findNextBin(uint24 currentBin, bool searchRight) external view returns (uint24 nextBin, bool found) {
        return bitmap.findNextBin(currentBin, searchRight);
    }
}

contract BinBitmapTest is Test {
    BinBitmapWrapper wrapper;

    function setUp() public {
        wrapper = new BinBitmapWrapper();
    }

    // ═══════════════════ SET / UNSET / IS_SET ═══════════════════

    function test_set_and_isSet() public {
        assertFalse(wrapper.isSet(100));
        wrapper.set(100);
        assertTrue(wrapper.isSet(100));
    }

    function test_unset() public {
        wrapper.set(100);
        assertTrue(wrapper.isSet(100));
        wrapper.unset(100);
        assertFalse(wrapper.isSet(100));
    }

    function test_set_multiple_bins() public {
        wrapper.set(100);
        wrapper.set(200);
        wrapper.set(300);
        assertTrue(wrapper.isSet(100));
        assertTrue(wrapper.isSet(200));
        assertTrue(wrapper.isSet(300));
        assertFalse(wrapper.isSet(150));
    }

    function test_set_zero() public {
        wrapper.set(0);
        assertTrue(wrapper.isSet(0));
    }

    function test_set_maxBin() public {
        uint24 maxBin = type(uint24).max;
        wrapper.set(maxBin);
        assertTrue(wrapper.isSet(maxBin));
    }

    // ═══════════════════ FIND NEXT BIN (RIGHT) ═══════════════════

    function test_findNextBin_right_sameWord() public {
        wrapper.set(100);
        wrapper.set(110);
        (uint24 next, bool found) = wrapper.findNextBin(100, true);
        assertTrue(found);
        assertEq(next, 110);
    }

    function test_findNextBin_right_differentWord() public {
        wrapper.set(100);
        wrapper.set(500); // Different L0 word (100/256 = 0, 500/256 = 1)
        (uint24 next, bool found) = wrapper.findNextBin(100, true);
        assertTrue(found);
        assertEq(next, 500);
    }

    function test_findNextBin_right_crossLevel1() public {
        // Bins far apart to cross L1 boundary
        uint24 bin1 = 1000;
        uint24 bin2 = 70000; // Different L1 group
        wrapper.set(bin1);
        wrapper.set(bin2);
        (uint24 next, bool found) = wrapper.findNextBin(bin1, true);
        assertTrue(found);
        assertEq(next, bin2);
    }

    function test_findNextBin_right_notFound() public {
        wrapper.set(100);
        (uint24 next, bool found) = wrapper.findNextBin(100, true);
        // Only bin 100 is set, and we search right from 100 (exclusive)
        // There should be nothing
        assertFalse(found);
        assertEq(next, 0);
    }

    // ═══════════════════ FIND NEXT BIN (LEFT) ═══════════════════

    function test_findNextBin_left_sameWord() public {
        wrapper.set(100);
        wrapper.set(110);
        (uint24 next, bool found) = wrapper.findNextBin(110, false);
        assertTrue(found);
        assertEq(next, 100);
    }

    function test_findNextBin_left_differentWord() public {
        wrapper.set(100);
        wrapper.set(500);
        (uint24 next, bool found) = wrapper.findNextBin(500, false);
        assertTrue(found);
        assertEq(next, 100);
    }

    function test_findNextBin_left_crossLevel1() public {
        uint24 bin1 = 1000;
        uint24 bin2 = 70000;
        wrapper.set(bin1);
        wrapper.set(bin2);
        (uint24 next, bool found) = wrapper.findNextBin(bin2, false);
        assertTrue(found);
        assertEq(next, bin1);
    }

    function test_findNextBin_left_notFound() public {
        wrapper.set(100);
        (uint24 next, bool found) = wrapper.findNextBin(100, false);
        // Search left from 100 (exclusive), nothing below
        assertFalse(found);
        assertEq(next, 0);
    }

    // ═══════════════════ EDGE CASES ═══════════════════

    function test_findNextBin_adjacent() public {
        wrapper.set(100);
        wrapper.set(101);
        (uint24 next, bool found) = wrapper.findNextBin(100, true);
        assertTrue(found);
        assertEq(next, 101);

        (next, found) = wrapper.findNextBin(101, false);
        assertTrue(found);
        assertEq(next, 100);
    }

    function test_unset_then_find() public {
        wrapper.set(100);
        wrapper.set(200);
        wrapper.set(300);

        // Remove middle bin
        wrapper.unset(200);

        (uint24 next, bool found) = wrapper.findNextBin(100, true);
        assertTrue(found);
        assertEq(next, 300, "Should skip unset bin 200");
    }

    function test_consecutive_bins() public {
        // Set many consecutive bins
        for (uint24 i = 1000; i < 1020; i++) {
            wrapper.set(i);
        }

        (uint24 next, bool found) = wrapper.findNextBin(1004, true);
        assertTrue(found);
        assertEq(next, 1005);

        (next, found) = wrapper.findNextBin(1004, false);
        assertTrue(found);
        assertEq(next, 1003);
    }

    // ═══════════════════ FUZZ TESTS ═══════════════════

    function testFuzz_set_isSet_roundTrip(uint24 binId) public {
        assertFalse(wrapper.isSet(binId));
        wrapper.set(binId);
        assertTrue(wrapper.isSet(binId));
        wrapper.unset(binId);
        assertFalse(wrapper.isSet(binId));
    }
}
