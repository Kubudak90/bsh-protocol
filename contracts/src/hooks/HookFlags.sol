// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title HookFlags
/// @notice Encodes and decodes hook permission flags from the hook contract address.
/// @dev The last 14 bits of a hook address encode its tier and active callbacks:
///      [13:12] = Tier (00=T0, 01=T1, 10=T2, 11=T3)
///      [11]    = beforeInitialize
///      [10]    = afterInitialize
///      [9]     = beforeSwap
///      [8]     = afterSwap
///      [7]     = onBinCross
///      [6]     = beforeMint
///      [5]     = afterMint
///      [4]     = beforeBurn
///      [3]     = afterBurn
///      [2]     = getDynamicFee
///      [1]     = beforeSwapReturnDelta (Tier 3 only)
///      [0]     = afterSwapReturnDelta  (Tier 3 only)
library HookFlags {
    // ═══════════════════ BIT MASKS ═══════════════════

    uint160 constant TIER_MASK              = 0x3000; // bits [13:12]
    uint160 constant BEFORE_INITIALIZE_FLAG = 0x0800; // bit 11
    uint160 constant AFTER_INITIALIZE_FLAG  = 0x0400; // bit 10
    uint160 constant BEFORE_SWAP_FLAG       = 0x0200; // bit 9
    uint160 constant AFTER_SWAP_FLAG        = 0x0100; // bit 8
    uint160 constant ON_BIN_CROSS_FLAG      = 0x0080; // bit 7
    uint160 constant BEFORE_MINT_FLAG       = 0x0040; // bit 6
    uint160 constant AFTER_MINT_FLAG        = 0x0020; // bit 5
    uint160 constant BEFORE_BURN_FLAG       = 0x0010; // bit 4
    uint160 constant AFTER_BURN_FLAG        = 0x0008; // bit 3
    uint160 constant GET_DYNAMIC_FEE_FLAG   = 0x0004; // bit 2
    uint160 constant BEFORE_SWAP_RETURN_DELTA_FLAG = 0x0002; // bit 1
    uint160 constant AFTER_SWAP_RETURN_DELTA_FLAG  = 0x0001; // bit 0

    // ═══════════════════ TIER ═══════════════════

    /// @notice Extract the tier (0-3) from a hook address.
    /// @param hook The hook contract address.
    /// @return tier The hook tier (0, 1, 2, or 3).
    function getTier(address hook) internal pure returns (uint8 tier) {
        tier = uint8((uint160(hook) & TIER_MASK) >> 12);
    }

    // ═══════════════════ FLAG CHECKS ═══════════════════

    /// @notice Check if the hook has beforeInitialize enabled.
    function hasBeforeInitialize(address hook) internal pure returns (bool) {
        return (uint160(hook) & BEFORE_INITIALIZE_FLAG) != 0;
    }

    /// @notice Check if the hook has afterInitialize enabled.
    function hasAfterInitialize(address hook) internal pure returns (bool) {
        return (uint160(hook) & AFTER_INITIALIZE_FLAG) != 0;
    }

    /// @notice Check if the hook has beforeSwap enabled.
    function hasBeforeSwap(address hook) internal pure returns (bool) {
        return (uint160(hook) & BEFORE_SWAP_FLAG) != 0;
    }

    /// @notice Check if the hook has afterSwap enabled.
    function hasAfterSwap(address hook) internal pure returns (bool) {
        return (uint160(hook) & AFTER_SWAP_FLAG) != 0;
    }

    /// @notice Check if the hook has onBinCross enabled.
    function hasOnBinCross(address hook) internal pure returns (bool) {
        return (uint160(hook) & ON_BIN_CROSS_FLAG) != 0;
    }

    /// @notice Check if the hook has beforeMint enabled.
    function hasBeforeMint(address hook) internal pure returns (bool) {
        return (uint160(hook) & BEFORE_MINT_FLAG) != 0;
    }

    /// @notice Check if the hook has afterMint enabled.
    function hasAfterMint(address hook) internal pure returns (bool) {
        return (uint160(hook) & AFTER_MINT_FLAG) != 0;
    }

    /// @notice Check if the hook has beforeBurn enabled.
    function hasBeforeBurn(address hook) internal pure returns (bool) {
        return (uint160(hook) & BEFORE_BURN_FLAG) != 0;
    }

    /// @notice Check if the hook has afterBurn enabled.
    function hasAfterBurn(address hook) internal pure returns (bool) {
        return (uint160(hook) & AFTER_BURN_FLAG) != 0;
    }

    /// @notice Check if the hook has getDynamicFee enabled.
    function hasGetDynamicFee(address hook) internal pure returns (bool) {
        return (uint160(hook) & GET_DYNAMIC_FEE_FLAG) != 0;
    }

    /// @notice Check if the hook has beforeSwapReturnDelta enabled (Tier 3 only).
    function hasBeforeSwapReturnDelta(address hook) internal pure returns (bool) {
        return (uint160(hook) & BEFORE_SWAP_RETURN_DELTA_FLAG) != 0;
    }

    /// @notice Check if the hook has afterSwapReturnDelta enabled (Tier 3 only).
    function hasAfterSwapReturnDelta(address hook) internal pure returns (bool) {
        return (uint160(hook) & AFTER_SWAP_RETURN_DELTA_FLAG) != 0;
    }

    // ═══════════════════ VALIDATION ═══════════════════

    /// @notice Validate that the hook address flags are internally consistent.
    /// @dev Enforces tier-based permission rules:
    ///      - Tier 0: No getDynamicFee, no beforeSwap, no beforeMint, no beforeBurn, no returnDelta flags.
    ///      - Tier 1: getDynamicFee allowed. No beforeSwap/Mint/Burn, no returnDelta flags.
    ///      - Tier 2: beforeSwap/Mint/Burn allowed. No returnDelta flags.
    ///      - Tier 3: All flags allowed.
    /// @param hook The hook contract address to validate.
    function validateFlags(address hook) internal pure {
        if (hook == address(0)) return;

        uint8 tier = getTier(hook);

        if (tier == 0) {
            // Tier 0: View-only. Cannot modify fees, control flow, or deltas.
            require(!hasGetDynamicFee(hook), "HookFlags: T0_NO_DYNAMIC_FEE");
            require(!hasBeforeSwap(hook), "HookFlags: T0_NO_BEFORE_SWAP");
            require(!hasBeforeMint(hook), "HookFlags: T0_NO_BEFORE_MINT");
            require(!hasBeforeBurn(hook), "HookFlags: T0_NO_BEFORE_BURN");
            require(!hasBeforeSwapReturnDelta(hook), "HookFlags: T0_NO_RETURN_DELTA");
            require(!hasAfterSwapReturnDelta(hook), "HookFlags: T0_NO_RETURN_DELTA");
        } else if (tier == 1) {
            // Tier 1: Fee modification. Cannot control flow or deltas.
            require(!hasBeforeSwap(hook), "HookFlags: T1_NO_BEFORE_SWAP");
            require(!hasBeforeMint(hook), "HookFlags: T1_NO_BEFORE_MINT");
            require(!hasBeforeBurn(hook), "HookFlags: T1_NO_BEFORE_BURN");
            require(!hasBeforeSwapReturnDelta(hook), "HookFlags: T1_NO_RETURN_DELTA");
            require(!hasAfterSwapReturnDelta(hook), "HookFlags: T1_NO_RETURN_DELTA");
        } else if (tier == 2) {
            // Tier 2: Flow control. Cannot modify deltas.
            require(!hasBeforeSwapReturnDelta(hook), "HookFlags: T2_NO_RETURN_DELTA");
            require(!hasAfterSwapReturnDelta(hook), "HookFlags: T2_NO_RETURN_DELTA");
        }
        // Tier 3: All flags allowed.
    }
}
