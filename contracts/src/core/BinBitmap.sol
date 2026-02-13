// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title BinBitmap
/// @notice 3-level hierarchical bitmap for O(1) next-occupied-bin lookup.
/// @dev Supports ~16.7 million bins (2^24). The hierarchy:
///      - Level 0: mapping(uint16 => uint256) -- each bit = 1 bin (256 bins per word)
///      - Level 1: mapping(uint8 => uint256)  -- each bit = 256 bins (1 Level 0 word)
///      - Level 2: uint256                    -- each bit = 65536 bins (1 Level 1 word)
///
///      Bin ID decomposition (24 bits):
///        level0Key = binId >> 8        (upper 16 bits)
///        level0Bit = binId & 0xFF      (lower 8 bits)
///        level1Key = binId >> 16       (upper 8 bits)
///        level1Bit = (binId >> 8) & 0xFF (middle 8 bits)
///        level2Bit = binId >> 16       (upper 8 bits)
library BinBitmap {
    struct Bitmap {
        mapping(uint16 => uint256) level0;
        mapping(uint8 => uint256) level1;
        uint256 level2;
    }

    /// @notice Set a bit in the bitmap, indicating a bin has liquidity.
    /// @param self The bitmap storage reference.
    /// @param binId The bin ID to set.
    function set(Bitmap storage self, uint24 binId) internal {
        self.level0[uint16(binId >> 8)] |= (1 << (binId & 0xFF));
        self.level1[uint8(binId >> 16)] |= (1 << ((binId >> 8) & 0xFF));
        self.level2 |= (1 << (binId >> 16));
    }

    /// @notice Unset a bit in the bitmap, indicating a bin is now empty.
    /// @dev Also clears upper-level bits if the lower-level word becomes zero.
    /// @param self The bitmap storage reference.
    /// @param binId The bin ID to unset.
    function unset(Bitmap storage self, uint24 binId) internal {
        uint16 l0Key = uint16(binId >> 8);
        self.level0[l0Key] &= ~(1 << (binId & 0xFF));

        if (self.level0[l0Key] == 0) {
            uint8 l1Key = uint8(binId >> 16);
            self.level1[l1Key] &= ~(1 << ((binId >> 8) & 0xFF));

            if (self.level1[l1Key] == 0) {
                self.level2 &= ~(1 << (binId >> 16));
            }
        }
    }

    /// @notice Check if a bin has its bit set (has liquidity).
    /// @param self The bitmap storage reference.
    /// @param binId The bin ID to check.
    /// @return True if the bin's bit is set.
    function isSet(Bitmap storage self, uint24 binId) internal view returns (bool) {
        return (self.level0[uint16(binId >> 8)] & (1 << (binId & 0xFF))) != 0;
    }

    /// @notice Find the next occupied bin in the given direction.
    /// @param self The bitmap storage reference.
    /// @param currentBin The bin to start searching from (exclusive).
    /// @param searchRight True to search for higher bin IDs, false for lower.
    /// @return nextBin The next occupied bin ID.
    /// @return found True if a next occupied bin was found.
    function findNextBin(
        Bitmap storage self,
        uint24 currentBin,
        bool searchRight
    ) internal view returns (uint24 nextBin, bool found) {
        if (searchRight) {
            return _findRight(self, currentBin);
        } else {
            return _findLeft(self, currentBin);
        }
    }

    /// @dev Given an L1 key and L1 bit position, descend to find the first set bin in L0.
    function _descendFromL1(
        Bitmap storage self,
        uint8 l1Key,
        uint8 l1BitPos
    ) private view returns (uint24 binId, bool ok) {
        uint16 l0Key = uint16((uint16(l1Key) << 8) | l1BitPos);
        uint256 l0Word = self.level0[l0Key];
        if (l0Word != 0) {
            return (uint24((uint24(l0Key) << 8) | _lsb(l0Word)), true);
        }
        return (0, false);
    }

    /// @dev Given an L1 key and L1 bit position, descend to find the last set bin in L0.
    function _descendFromL1Last(
        Bitmap storage self,
        uint8 l1Key,
        uint8 l1BitPos
    ) private view returns (uint24 binId, bool ok) {
        uint16 l0Key = uint16((uint16(l1Key) << 8) | l1BitPos);
        uint256 l0Word = self.level0[l0Key];
        if (l0Word != 0) {
            return (uint24((uint24(l0Key) << 8) | _msb(l0Word)), true);
        }
        return (0, false);
    }

    /// @dev Search L1 and L0 for the next set bit to the right, starting from a given L1 position.
    function _searchL1Right(
        Bitmap storage self,
        uint8 l1Key,
        uint8 l1StartBit
    ) private view returns (uint24 binId, bool ok) {
        if (l1StartBit > 255) return (0, false);
        uint256 l1Word = self.level1[l1Key] & (~uint256(0) << l1StartBit);
        if (l1Word != 0) {
            return _descendFromL1(self, l1Key, _lsb(l1Word));
        }
        return (0, false);
    }

    /// @dev Search L1 and L0 for the last set bit to the left, starting from a given L1 position.
    function _searchL1Left(
        Bitmap storage self,
        uint8 l1Key,
        uint8 l1MaxBit
    ) private view returns (uint24 binId, bool ok) {
        if (l1MaxBit == 0) return (0, false);
        uint256 l1Mask = (uint256(1) << l1MaxBit) - 1;
        uint256 l1Word = self.level1[l1Key] & l1Mask;
        if (l1Word != 0) {
            return _descendFromL1Last(self, l1Key, _msb(l1Word));
        }
        return (0, false);
    }

    /// @dev Find the next set bit to the right (higher bin IDs) of currentBin.
    function _findRight(
        Bitmap storage self,
        uint24 currentBin
    ) private view returns (uint24 nextBin, bool found) {
        if (currentBin >= type(uint24).max) return (0, false);
        uint24 searchFrom = currentBin + 1;

        // --- Level 0: Check remaining bits in the current word ---
        {
            uint16 l0Key = uint16(searchFrom >> 8);
            uint256 l0Word = self.level0[l0Key] & (~uint256(0) << (searchFrom & 0xFF));
            if (l0Word != 0) {
                return (uint24((uint24(l0Key) << 8) | _lsb(l0Word)), true);
            }
        }

        // --- Level 1: Find the next set group in current L1 word ---
        {
            uint8 l1Key = uint8(searchFrom >> 16);
            uint8 l1StartBit = uint8((searchFrom >> 8) & 0xFF) + 1;

            (nextBin, found) = _searchL1Right(self, l1Key, l1StartBit);
            if (found) return (nextBin, true);

            // --- Level 2: Find the next set group ---
            uint256 l2Word = self.level2 & (~uint256(0) << (uint256(l1Key) + 1));
            if (l2Word != 0) {
                uint8 l2BitPos = _lsb(l2Word);
                // Descend: L2 -> L1 (first set bit) -> L0 (first set bit)
                uint256 newL1Word = self.level1[l2BitPos];
                if (newL1Word != 0) {
                    return _descendFromL1(self, l2BitPos, _lsb(newL1Word));
                }
            }
        }

        return (0, false);
    }

    /// @dev Find the next set bit to the left (lower bin IDs) of currentBin.
    function _findLeft(
        Bitmap storage self,
        uint24 currentBin
    ) private view returns (uint24 nextBin, bool found) {
        if (currentBin == 0) return (0, false);
        uint24 searchFrom = currentBin - 1;

        // --- Level 0: Check remaining bits in the current word ---
        {
            uint16 l0Key = uint16(searchFrom >> 8);
            uint8 l0Bit = uint8(searchFrom & 0xFF);
            uint256 mask = l0Bit == 255
                ? type(uint256).max
                : ((uint256(1) << (uint256(l0Bit) + 1)) - 1);
            uint256 l0Word = self.level0[l0Key] & mask;
            if (l0Word != 0) {
                return (uint24((uint24(l0Key) << 8) | _msb(l0Word)), true);
            }
        }

        // --- Level 1: Find the previous set group in current L1 word ---
        {
            uint8 l1Key = uint8(searchFrom >> 16);
            uint8 l1BitRaw = uint8((searchFrom >> 8) & 0xFF);

            (nextBin, found) = _searchL1Left(self, l1Key, l1BitRaw);
            if (found) return (nextBin, true);

            // --- Level 2: Find the previous set group ---
            if (l1Key > 0) {
                uint256 l2Mask = (uint256(1) << l1Key) - 1;
                uint256 l2Word = self.level2 & l2Mask;
                if (l2Word != 0) {
                    uint8 l2BitPos = _msb(l2Word);
                    uint256 newL1Word = self.level1[l2BitPos];
                    if (newL1Word != 0) {
                        return _descendFromL1Last(self, l2BitPos, _msb(newL1Word));
                    }
                }
            }
        }

        return (0, false);
    }

    /// @dev Find the position of the least significant bit (rightmost set bit).
    /// @param x Non-zero uint256 value.
    /// @return pos The bit position (0-255).
    function _lsb(uint256 x) private pure returns (uint8 pos) {
        require(x != 0, "BinBitmap: LSB_ZERO");
        assembly {
            let isolated := and(x, sub(0, x))
            pos := 0
            if iszero(lt(isolated, 0x100000000000000000000000000000000)) {
                isolated := shr(128, isolated)
                pos := add(pos, 128)
            }
            if iszero(lt(isolated, 0x10000000000000000)) {
                isolated := shr(64, isolated)
                pos := add(pos, 64)
            }
            if iszero(lt(isolated, 0x100000000)) {
                isolated := shr(32, isolated)
                pos := add(pos, 32)
            }
            if iszero(lt(isolated, 0x10000)) {
                isolated := shr(16, isolated)
                pos := add(pos, 16)
            }
            if iszero(lt(isolated, 0x100)) {
                isolated := shr(8, isolated)
                pos := add(pos, 8)
            }
            if iszero(lt(isolated, 0x10)) {
                isolated := shr(4, isolated)
                pos := add(pos, 4)
            }
            if iszero(lt(isolated, 0x4)) {
                isolated := shr(2, isolated)
                pos := add(pos, 2)
            }
            if iszero(lt(isolated, 0x2)) {
                pos := add(pos, 1)
            }
        }
    }

    /// @dev Find the position of the most significant bit (leftmost set bit).
    /// @param x Non-zero uint256 value.
    /// @return pos The bit position (0-255).
    function _msb(uint256 x) private pure returns (uint8 pos) {
        require(x != 0, "BinBitmap: MSB_ZERO");
        assembly {
            pos := 0
            if iszero(lt(x, 0x100000000000000000000000000000000)) {
                x := shr(128, x)
                pos := add(pos, 128)
            }
            if iszero(lt(x, 0x10000000000000000)) {
                x := shr(64, x)
                pos := add(pos, 64)
            }
            if iszero(lt(x, 0x100000000)) {
                x := shr(32, x)
                pos := add(pos, 32)
            }
            if iszero(lt(x, 0x10000)) {
                x := shr(16, x)
                pos := add(pos, 16)
            }
            if iszero(lt(x, 0x100)) {
                x := shr(8, x)
                pos := add(pos, 8)
            }
            if iszero(lt(x, 0x10)) {
                x := shr(4, x)
                pos := add(pos, 4)
            }
            if iszero(lt(x, 0x4)) {
                x := shr(2, x)
                pos := add(pos, 2)
            }
            if iszero(lt(x, 0x2)) {
                pos := add(pos, 1)
            }
        }
    }
}
