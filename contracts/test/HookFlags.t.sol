// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/hooks/HookFlags.sol";

/// @dev Wrapper contract to expose library functions as external calls for revert testing.
contract HookFlagsWrapper {
    function validateFlags(address hook) external pure {
        HookFlags.validateFlags(hook);
    }

    function getTier(address hook) external pure returns (uint8) {
        return HookFlags.getTier(hook);
    }
}

contract HookFlagsTest is Test {
    HookFlagsWrapper wrapper;

    function setUp() public {
        wrapper = new HookFlagsWrapper();
    }

    // ═══════════════════ HELPERS ═══════════════════

    /// @dev Construct an address with specific last 14 bits.
    function _makeHookAddress(uint16 flags14bit) internal pure returns (address) {
        uint160 val = uint160(flags14bit & 0x3FFF);
        val |= (uint160(0xDEAD) << 144);
        return address(val);
    }

    // ═══════════════════ TIER EXTRACTION ═══════════════════

    function test_getTier_0() public pure {
        address hook = _makeHookAddress(0x0000);
        assertEq(HookFlags.getTier(hook), 0);
    }

    function test_getTier_1() public pure {
        address hook = _makeHookAddress(0x1000);
        assertEq(HookFlags.getTier(hook), 1);
    }

    function test_getTier_2() public pure {
        address hook = _makeHookAddress(0x2000);
        assertEq(HookFlags.getTier(hook), 2);
    }

    function test_getTier_3() public pure {
        address hook = _makeHookAddress(0x3000);
        assertEq(HookFlags.getTier(hook), 3);
    }

    // ═══════════════════ INDIVIDUAL FLAG CHECKS ═══════════════════

    function test_hasBeforeInitialize() public pure {
        address hook = _makeHookAddress(0x0800);
        assertTrue(HookFlags.hasBeforeInitialize(hook));
        assertFalse(HookFlags.hasAfterInitialize(hook));
    }

    function test_hasAfterInitialize() public pure {
        address hook = _makeHookAddress(0x0400);
        assertTrue(HookFlags.hasAfterInitialize(hook));
        assertFalse(HookFlags.hasBeforeInitialize(hook));
    }

    function test_hasBeforeSwap() public pure {
        address hook = _makeHookAddress(0x2200);
        assertTrue(HookFlags.hasBeforeSwap(hook));
    }

    function test_hasAfterSwap() public pure {
        address hook = _makeHookAddress(0x0100);
        assertTrue(HookFlags.hasAfterSwap(hook));
    }

    function test_hasOnBinCross() public pure {
        address hook = _makeHookAddress(0x0080);
        assertTrue(HookFlags.hasOnBinCross(hook));
    }

    function test_hasBeforeMint() public pure {
        address hook = _makeHookAddress(0x2040);
        assertTrue(HookFlags.hasBeforeMint(hook));
    }

    function test_hasAfterMint() public pure {
        address hook = _makeHookAddress(0x0020);
        assertTrue(HookFlags.hasAfterMint(hook));
    }

    function test_hasBeforeBurn() public pure {
        address hook = _makeHookAddress(0x2010);
        assertTrue(HookFlags.hasBeforeBurn(hook));
    }

    function test_hasAfterBurn() public pure {
        address hook = _makeHookAddress(0x0008);
        assertTrue(HookFlags.hasAfterBurn(hook));
    }

    function test_hasGetDynamicFee() public pure {
        address hook = _makeHookAddress(0x1004);
        assertTrue(HookFlags.hasGetDynamicFee(hook));
    }

    function test_hasBeforeSwapReturnDelta() public pure {
        address hook = _makeHookAddress(0x3002);
        assertTrue(HookFlags.hasBeforeSwapReturnDelta(hook));
    }

    function test_hasAfterSwapReturnDelta() public pure {
        address hook = _makeHookAddress(0x3001);
        assertTrue(HookFlags.hasAfterSwapReturnDelta(hook));
    }

    function test_noFlags() public pure {
        address hook = _makeHookAddress(0x0000);
        assertFalse(HookFlags.hasBeforeInitialize(hook));
        assertFalse(HookFlags.hasAfterInitialize(hook));
        assertFalse(HookFlags.hasBeforeSwap(hook));
        assertFalse(HookFlags.hasAfterSwap(hook));
        assertFalse(HookFlags.hasOnBinCross(hook));
        assertFalse(HookFlags.hasBeforeMint(hook));
        assertFalse(HookFlags.hasAfterMint(hook));
        assertFalse(HookFlags.hasBeforeBurn(hook));
        assertFalse(HookFlags.hasAfterBurn(hook));
        assertFalse(HookFlags.hasGetDynamicFee(hook));
        assertFalse(HookFlags.hasBeforeSwapReturnDelta(hook));
        assertFalse(HookFlags.hasAfterSwapReturnDelta(hook));
    }

    function test_allFlags_tier3() public pure {
        address hook = _makeHookAddress(0x3FFF);
        assertEq(HookFlags.getTier(hook), 3);
        assertTrue(HookFlags.hasBeforeInitialize(hook));
        assertTrue(HookFlags.hasAfterInitialize(hook));
        assertTrue(HookFlags.hasBeforeSwap(hook));
        assertTrue(HookFlags.hasAfterSwap(hook));
        assertTrue(HookFlags.hasOnBinCross(hook));
        assertTrue(HookFlags.hasBeforeMint(hook));
        assertTrue(HookFlags.hasAfterMint(hook));
        assertTrue(HookFlags.hasBeforeBurn(hook));
        assertTrue(HookFlags.hasAfterBurn(hook));
        assertTrue(HookFlags.hasGetDynamicFee(hook));
        assertTrue(HookFlags.hasBeforeSwapReturnDelta(hook));
        assertTrue(HookFlags.hasAfterSwapReturnDelta(hook));
    }

    // ═══════════════════ VALIDATION (via external wrapper) ═══════════════════

    function test_validateFlags_zeroAddress() public view {
        wrapper.validateFlags(address(0));
    }

    function test_validateFlags_tier0_valid() public view {
        address hook = _makeHookAddress(0x0120);
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier0_withDynamicFee_reverts() public {
        address hook = _makeHookAddress(0x0004);
        vm.expectRevert("HookFlags: T0_NO_DYNAMIC_FEE");
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier0_withBeforeSwap_reverts() public {
        address hook = _makeHookAddress(0x0200);
        vm.expectRevert("HookFlags: T0_NO_BEFORE_SWAP");
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier0_withBeforeMint_reverts() public {
        address hook = _makeHookAddress(0x0040);
        vm.expectRevert("HookFlags: T0_NO_BEFORE_MINT");
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier0_withBeforeBurn_reverts() public {
        address hook = _makeHookAddress(0x0010);
        vm.expectRevert("HookFlags: T0_NO_BEFORE_BURN");
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier0_withReturnDelta_reverts() public {
        address hook = _makeHookAddress(0x0002);
        vm.expectRevert("HookFlags: T0_NO_RETURN_DELTA");
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier1_valid() public view {
        address hook = _makeHookAddress(0x1104);
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier1_withBeforeSwap_reverts() public {
        address hook = _makeHookAddress(0x1200);
        vm.expectRevert("HookFlags: T1_NO_BEFORE_SWAP");
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier1_withReturnDelta_reverts() public {
        address hook = _makeHookAddress(0x1001);
        vm.expectRevert("HookFlags: T1_NO_RETURN_DELTA");
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier2_valid() public view {
        address hook = _makeHookAddress(0x2204);
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier2_withReturnDelta_reverts() public {
        address hook = _makeHookAddress(0x2001);
        vm.expectRevert("HookFlags: T2_NO_RETURN_DELTA");
        wrapper.validateFlags(hook);
    }

    function test_validateFlags_tier3_allValid() public view {
        address hook = _makeHookAddress(0x3FFF);
        wrapper.validateFlags(hook);
    }
}
