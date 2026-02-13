// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/core/BinEngine.sol";
import "../src/core/BinBitmap.sol";
import "../src/libraries/BinMath.sol";
import "../src/libraries/SafeCast.sol";

/// @dev Wrapper contract to expose BinEngine library functions against storage.
contract BinEngineWrapper {
    using BinEngine for BinEngine.PoolState;
    using BinBitmap for BinBitmap.Bitmap;

    // Pool state stored in contract storage
    BinEngine.PoolState internal pool;
    uint16 public binStep;

    function initialize(uint24 activeBinId, uint24 baseFee, uint24 protocolFee, uint16 _binStep) external {
        pool.activeBinId = activeBinId;
        pool.baseFee = baseFee;
        pool.protocolFee = protocolFee;
        pool.initialized = true;
        binStep = _binStep;
    }

    function swap(
        bool swapForY,
        uint128 amountIn,
        uint24 feeBps
    ) external returns (uint128 amountOut, uint24 binsCrossed) {
        return BinEngine.swap(pool, binStep, swapForY, amountIn, feeBps);
    }

    function mint(
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) external returns (uint128 amountX, uint128 amountY) {
        return BinEngine.mint(pool, binStep, binIds, amounts);
    }

    function burn(
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) external returns (uint128 amountX, uint128 amountY) {
        return BinEngine.burn(pool, binIds, amounts);
    }

    // View helpers
    function getActiveBinId() external view returns (uint24) {
        return pool.activeBinId;
    }

    function getBin(uint24 binId) external view returns (
        uint128 reserveX,
        uint128 reserveY,
        uint256 totalSupply,
        uint256 accFeeXPerShare,
        uint256 accFeeYPerShare
    ) {
        BinEngine.Bin storage bin = pool.bins[binId];
        return (bin.reserveX, bin.reserveY, bin.totalSupply, bin.accFeeXPerShare, bin.accFeeYPerShare);
    }

    function isBinSet(uint24 binId) external view returns (bool) {
        return pool.bitmap.isSet(binId);
    }
}

contract BinEngineTest is Test {
    BinEngineWrapper engine;

    uint24 constant OFFSET = 8_388_608;
    uint256 constant SCALE = 1 << 128;

    // Default test pool params
    uint24 constant ACTIVE_BIN = OFFSET; // price = 1.0
    uint24 constant BASE_FEE = 30; // 0.3%
    uint24 constant PROTOCOL_FEE = 0;
    uint16 constant BIN_STEP = 10; // 0.1%

    function setUp() public {
        engine = new BinEngineWrapper();
        engine.initialize(ACTIVE_BIN, BASE_FEE, PROTOCOL_FEE, BIN_STEP);
    }

    // ═══════════════════ HELPER ═══════════════════

    function _mintSingleBin(uint24 binId, uint256 amount) internal returns (uint128 x, uint128 y) {
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = binId;
        amounts[0] = amount;
        (x, y) = engine.mint(binIds, amounts);
    }

    function _mintMultipleBins(uint24[] memory binIds, uint256[] memory amounts) internal returns (uint128 x, uint128 y) {
        (x, y) = engine.mint(binIds, amounts);
    }

    // ═══════════════════ MINT TESTS ═══════════════════

    function test_mint_singleBin_aboveActive() public {
        // Mint liquidity above the active bin → only X required
        uint24 binId = ACTIVE_BIN + 5;
        (uint128 x, uint128 y) = _mintSingleBin(binId, 10_000);

        assertGt(x, 0, "Should require X tokens above active bin");
        assertEq(y, 0, "Should NOT require Y tokens above active bin");

        (uint128 rX, uint128 rY, uint256 supply, , ) = engine.getBin(binId);
        assertEq(rX, x);
        assertEq(rY, 0);
        assertEq(supply, 10_000);
        assertTrue(engine.isBinSet(binId));
    }

    function test_mint_singleBin_belowActive() public {
        // Mint liquidity below the active bin → only Y required
        uint24 binId = ACTIVE_BIN - 5;
        (uint128 x, uint128 y) = _mintSingleBin(binId, 10_000);

        assertEq(x, 0, "Should NOT require X tokens below active bin");
        assertGt(y, 0, "Should require Y tokens below active bin");

        (, uint128 rY, uint256 supply, , ) = engine.getBin(binId);
        assertEq(rY, y);
        assertEq(supply, 10_000);
    }

    function test_mint_singleBin_activeBin() public {
        // Mint at the active bin → both X and Y required
        (uint128 x, uint128 y) = _mintSingleBin(ACTIVE_BIN, 10_000);

        assertGt(x, 0, "Should require X tokens at active bin");
        assertGt(y, 0, "Should require Y tokens at active bin");
    }

    function test_mint_multipleBins() public {
        uint24[] memory binIds = new uint24[](3);
        uint256[] memory amounts = new uint256[](3);

        binIds[0] = ACTIVE_BIN - 2; // Below: Y only
        binIds[1] = ACTIVE_BIN;     // Active: X + Y
        binIds[2] = ACTIVE_BIN + 2; // Above: X only

        amounts[0] = 5_000;
        amounts[1] = 10_000;
        amounts[2] = 5_000;

        (uint128 totalX, uint128 totalY) = _mintMultipleBins(binIds, amounts);
        assertGt(totalX, 0);
        assertGt(totalY, 0);

        // Verify all bins are set in bitmap
        assertTrue(engine.isBinSet(ACTIVE_BIN - 2));
        assertTrue(engine.isBinSet(ACTIVE_BIN));
        assertTrue(engine.isBinSet(ACTIVE_BIN + 2));
    }

    function test_mint_belowMinimumLiquidity_reverts() public {
        vm.expectRevert("BinEngine: BELOW_MINIMUM_LIQUIDITY");
        _mintSingleBin(ACTIVE_BIN + 1, 999); // Below MINIMUM_LIQUIDITY = 1000
    }

    function test_mint_zeroAmount_reverts() public {
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN;
        amounts[0] = 0;

        vm.expectRevert("BinEngine: ZERO_MINT_AMOUNT");
        engine.mint(binIds, amounts);
    }

    function test_mint_lengthMismatch_reverts() public {
        uint24[] memory binIds = new uint24[](2);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN;
        binIds[1] = ACTIVE_BIN + 1;
        amounts[0] = 10_000;

        vm.expectRevert("BinEngine: LENGTH_MISMATCH");
        engine.mint(binIds, amounts);
    }

    // ═══════════════════ BURN TESTS ═══════════════════

    function test_burn_singleBin() public {
        // First mint
        uint24 binId = ACTIVE_BIN + 3;
        _mintSingleBin(binId, 10_000);

        (uint128 rXBefore, , uint256 supplyBefore, , ) = engine.getBin(binId);
        assertEq(supplyBefore, 10_000);

        // Burn half
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = binId;
        amounts[0] = 5_000;

        (uint128 burnX, uint128 burnY) = engine.burn(binIds, amounts);
        assertEq(burnX, rXBefore / 2, "Should return half X reserves");
        assertEq(burnY, 0, "No Y in this bin");

        (, , uint256 supplyAfter, , ) = engine.getBin(binId);
        assertEq(supplyAfter, 5_000);
    }

    function test_burn_fullAmount_clearsBitmap() public {
        uint24 binId = ACTIVE_BIN + 3;
        _mintSingleBin(binId, 10_000);
        assertTrue(engine.isBinSet(binId));

        // Burn everything
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = binId;
        amounts[0] = 10_000;

        engine.burn(binIds, amounts);
        assertFalse(engine.isBinSet(binId), "Bitmap should be cleared after full burn");
    }

    function test_burn_insufficientLiquidity_reverts() public {
        uint24 binId = ACTIVE_BIN + 3;
        _mintSingleBin(binId, 10_000);

        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = binId;
        amounts[0] = 10_001;

        vm.expectRevert("BinEngine: INSUFFICIENT_LIQUIDITY");
        engine.burn(binIds, amounts);
    }

    // ═══════════════════ SWAP TESTS ═══════════════════

    function test_swap_singleBin_xForY() public {
        // Setup: add liquidity to active bin
        _mintSingleBin(ACTIVE_BIN, 100_000);

        (, uint128 rYBefore, , , ) = engine.getBin(ACTIVE_BIN);
        assertGt(rYBefore, 0, "Should have Y reserve");

        // Swap: X → Y (small amount, stays in single bin)
        uint128 amountIn = 100;
        (uint128 amountOut, uint24 binsCrossed) = engine.swap(true, amountIn, BASE_FEE);

        assertGt(amountOut, 0, "Should receive Y tokens");
        assertEq(binsCrossed, 0, "Should not cross bins for small swap");

        // Verify active bin didn't change
        assertEq(engine.getActiveBinId(), ACTIVE_BIN);

        // Verify reserves updated
        (uint128 rXAfter, uint128 rYAfter, , , ) = engine.getBin(ACTIVE_BIN);
        assertGt(rXAfter, 0, "X reserve should increase");
        assertLt(rYAfter, rYBefore, "Y reserve should decrease");
    }

    function test_swap_singleBin_yForX() public {
        // Setup
        _mintSingleBin(ACTIVE_BIN, 100_000);

        (uint128 rXBefore, , , , ) = engine.getBin(ACTIVE_BIN);
        assertGt(rXBefore, 0);

        // Swap: Y → X
        uint128 amountIn = 100;
        (uint128 amountOut, uint24 binsCrossed) = engine.swap(false, amountIn, BASE_FEE);

        assertGt(amountOut, 0);
        assertEq(binsCrossed, 0);
    }

    function test_swap_multiBin_xForY() public {
        // Setup: add liquidity to multiple bins below and at active
        _mintSingleBin(ACTIVE_BIN, 10_000);
        _mintSingleBin(ACTIVE_BIN - 1, 10_000);
        _mintSingleBin(ACTIVE_BIN - 2, 10_000);

        // Get total Y available
        (, uint128 rY0, , , ) = engine.getBin(ACTIVE_BIN);
        (, uint128 rY1, , , ) = engine.getBin(ACTIVE_BIN - 1);
        (, uint128 rY2, , , ) = engine.getBin(ACTIVE_BIN - 2);

        // Swap a large amount to cross multiple bins
        // We need enough X to deplete multiple bins' Y reserves
        uint128 largeAmount = uint128(rY0) * 5; // Should deplete active bin and need more

        (uint128 amountOut, uint24 binsCrossed) = engine.swap(true, largeAmount, BASE_FEE);

        assertGt(amountOut, 0, "Should receive output");
        // binsCrossed might be > 0 if we depleted bins
    }

    function test_swap_multiBin_yForX() public {
        // Setup: add liquidity to bins above and at active
        _mintSingleBin(ACTIVE_BIN, 10_000);
        _mintSingleBin(ACTIVE_BIN + 1, 10_000);
        _mintSingleBin(ACTIVE_BIN + 2, 10_000);

        // Get total X available
        (uint128 rX0, , , , ) = engine.getBin(ACTIVE_BIN);

        // Large Y→X swap
        uint128 largeAmount = uint128(rX0) * 5;

        (uint128 amountOut, uint24 binsCrossed) = engine.swap(false, largeAmount, BASE_FEE);
        assertGt(amountOut, 0);
    }

    function test_swap_zeroAmount_reverts() public {
        vm.expectRevert("BinEngine: ZERO_AMOUNT_IN");
        engine.swap(true, 0, BASE_FEE);
    }

    function test_swap_noLiquidity_reverts() public {
        // No liquidity at all
        vm.expectRevert(); // Should revert with no liquidity
        engine.swap(true, 1000, BASE_FEE);
    }

    function test_swap_feeAccumulation() public {
        _mintSingleBin(ACTIVE_BIN, 100_000);

        // Execute a swap with fees
        engine.swap(true, 10_000, 30); // 0.3% fee

        // Check that fees accumulated
        (, , , uint256 accFeeX, ) = engine.getBin(ACTIVE_BIN);
        assertGt(accFeeX, 0, "Fee should accumulate for X->Y swap");
    }

    function test_swap_zeroFee() public {
        _mintSingleBin(ACTIVE_BIN, 100_000);

        // Swap with zero fee
        (uint128 amountOutNoFee, ) = engine.swap(true, 1000, 0);

        // Reset state for comparison
        engine = new BinEngineWrapper();
        engine.initialize(ACTIVE_BIN, BASE_FEE, PROTOCOL_FEE, BIN_STEP);
        _mintSingleBin(ACTIVE_BIN, 100_000);

        (uint128 amountOutWithFee, ) = engine.swap(true, 1000, 30);

        assertGt(amountOutNoFee, amountOutWithFee, "Zero-fee swap should yield more output");
    }

    // ═══════════════════ INTEGRATION: MINT → SWAP → BURN ═══════════════════

    function test_fullLifecycle() public {
        // 1. Mint liquidity across multiple bins
        uint24[] memory binIds = new uint24[](5);
        uint256[] memory amounts = new uint256[](5);

        for (uint256 i = 0; i < 5; i++) {
            binIds[i] = uint24(ACTIVE_BIN - 2 + i);
            amounts[i] = 20_000;
        }

        (uint128 mintedX, uint128 mintedY) = engine.mint(binIds, amounts);
        assertGt(mintedX, 0);
        assertGt(mintedY, 0);

        // 2. Swap X → Y
        (uint128 swapOut1, ) = engine.swap(true, 5_000, BASE_FEE);
        assertGt(swapOut1, 0);

        // 3. Swap Y → X
        (uint128 swapOut2, ) = engine.swap(false, 5_000, BASE_FEE);
        assertGt(swapOut2, 0);

        // 4. Burn liquidity from all bins
        uint256[] memory burnAmounts = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            (, , uint256 supply, , ) = engine.getBin(binIds[i]);
            burnAmounts[i] = supply;
        }

        (uint128 burnedX, uint128 burnedY) = engine.burn(binIds, burnAmounts);
        // After fees, total returned might be slightly different
        assertGt(burnedX + burnedY, 0, "Should return some tokens");
    }

    // ═══════════════════ PROPORTIONAL MINT/BURN ═══════════════════

    function test_proportionalMintBurn() public {
        // First mint sets the reserves
        uint24 binId = ACTIVE_BIN + 5;
        _mintSingleBin(binId, 10_000);

        (uint128 rX1, , uint256 supply1, , ) = engine.getBin(binId);

        // Second mint should be proportional
        (uint128 x2, uint128 y2) = _mintSingleBin(binId, 10_000);
        assertEq(x2, rX1, "Second mint should require same X as first");
        assertEq(y2, 0, "Above active bin, Y should be 0");

        (, , uint256 supply2, , ) = engine.getBin(binId);
        assertEq(supply2, 20_000, "Total supply should double");
    }
}
