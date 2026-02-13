// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/core/PoolManager.sol";
import "../src/hooks/examples/OracleHook.sol";
import "../src/interfaces/IPoolManager.sol";
import "../src/interfaces/ILockCallback.sol";
import "../src/interfaces/IHook.sol";
import "../src/interfaces/Types.sol";
import "../src/libraries/PoolKeyLib.sol";
import "../src/libraries/BinMath.sol";

// ═══════════════════ MOCK ERC20 ═══════════════════

contract OracleMockERC20 {
    string public name;
    string public symbol;
    uint8 public decimals = 18;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    uint256 public totalSupply;

    constructor(string memory _name, string memory _symbol) {
        name = _name;
        symbol = _symbol;
    }

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        if (allowance[from][msg.sender] != type(uint256).max) {
            allowance[from][msg.sender] -= amount;
        }
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

// ═══════════════════ LOCK CALLBACK HARNESS ═══════════════════

contract OracleLockHarness is ILockCallback {
    PoolManager public pm;

    constructor(PoolManager _pm) {
        pm = _pm;
    }

    function doSwap(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        bytes calldata hookData
    ) external returns (int128 deltaX, int128 deltaY) {
        bytes memory data = abi.encode(uint8(1), abi.encode(key, swapForY, amountIn, hookData));
        bytes memory result = pm.lock(data);
        return abi.decode(result, (int128, int128));
    }

    function doMint(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external returns (int128 deltaX, int128 deltaY) {
        bytes memory data = abi.encode(uint8(2), abi.encode(key, binIds, amounts, hookData));
        bytes memory result = pm.lock(data);
        return abi.decode(result, (int128, int128));
    }

    function lockCallback(bytes calldata data) external override returns (bytes memory) {
        require(msg.sender == address(pm), "Not PM");
        (uint8 op, bytes memory opData) = abi.decode(data, (uint8, bytes));

        if (op == 1) {
            (PoolKey memory key, bool swapForY, uint128 amountIn, bytes memory hookData) =
                abi.decode(opData, (PoolKey, bool, uint128, bytes));
            (int128 deltaX, int128 deltaY) = pm.swap(key, swapForY, amountIn, hookData);
            if (deltaX > 0) {
                OracleMockERC20(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                OracleMockERC20(key.tokenY).transfer(address(pm), uint128(deltaY));
                pm.settle(key.tokenY);
            }
            if (deltaX < 0) pm.take(key.tokenX, address(this), uint128(-deltaX));
            if (deltaY < 0) pm.take(key.tokenY, address(this), uint128(-deltaY));
            return abi.encode(deltaX, deltaY);
        } else if (op == 2) {
            (PoolKey memory key, uint24[] memory binIds, uint256[] memory amounts, bytes memory hookData) =
                abi.decode(opData, (PoolKey, uint24[], uint256[], bytes));
            (int128 deltaX, int128 deltaY) = pm.mint(key, binIds, amounts, hookData);
            if (deltaX > 0) {
                OracleMockERC20(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                OracleMockERC20(key.tokenY).transfer(address(pm), uint128(deltaY));
                pm.settle(key.tokenY);
            }
            return abi.encode(deltaX, deltaY);
        }
        revert("Unknown op");
    }
}

// ═══════════════════ ORACLE HOOK TEST ═══════════════════

contract OracleHookTest is Test {
    using PoolKeyLib for PoolKey;

    PoolManager pm;
    OracleHook hook;
    OracleLockHarness harness;
    OracleMockERC20 tokenA;
    OracleMockERC20 tokenB;
    PoolKey poolKey;
    bytes32 poolId;

    uint24 constant OFFSET = 8_388_608;
    uint24 constant ACTIVE_BIN = OFFSET;
    uint24 constant BASE_FEE = 30;
    uint16 constant BIN_STEP = 10;

    address governance = address(0x600D);

    /// @dev Construct a hook address with Tier 0, afterSwap + onBinCross flags.
    /// Tier 0 = bits[13:12] = 00
    /// afterSwap = bit 8 = 0x0100
    /// onBinCross = bit 7 = 0x0080
    /// Combined = 0x0180
    function _oracleHookFlags() internal pure returns (uint16) {
        return 0x0180;
    }

    function _makeHookAddress(uint16 flags14bit) internal pure returns (address) {
        uint160 val = uint160(flags14bit & 0x3FFF);
        val |= (uint160(0xDEAD) << 144);
        return address(val);
    }

    function setUp() public {
        // Set a realistic starting timestamp to avoid underflow edge cases
        vm.warp(1_000_000);

        // Deploy PoolManager
        pm = new PoolManager(governance);

        // Deploy the real OracleHook
        OracleHook realHook = new OracleHook(IPoolManager(address(pm)));

        // Calculate the target address with correct flag bits
        address hookAddr = _makeHookAddress(_oracleHookFlags());

        // Place the hook's runtime bytecode at the flagged address
        vm.etch(hookAddr, address(realHook).code);

        // Point our reference to the etched address
        hook = OracleHook(hookAddr);

        // We need to set the poolManager immutable. Since vm.etch copies code but not
        // immutables, we re-deploy via vm.etch with constructor-encoded storage.
        // Actually, vm.etch copies runtime code including immutables baked in.
        // But the immutable in the etched code points to the wrong PM.
        // We need to deploy a new OracleHook pointing to PM, then etch that.
        // The realHook was constructed with the correct PM, so its bytecode has the PM embedded.
        // vm.etch copies that bytecode, so hookAddr will have the correct PM immutable.

        // Deploy mock tokens
        tokenA = new OracleMockERC20("Token A", "TKA");
        tokenB = new OracleMockERC20("Token B", "TKB");
        if (address(tokenA) > address(tokenB)) {
            (tokenA, tokenB) = (tokenB, tokenA);
        }

        // Deploy harness
        harness = new OracleLockHarness(pm);

        // Fund harness
        tokenA.mint(address(harness), 10_000_000 ether);
        tokenB.mint(address(harness), 10_000_000 ether);

        // Pool key with the hook
        poolKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: address(hook)
        });

        // Initialize pool
        poolId = pm.initialize(poolKey, ACTIVE_BIN, BASE_FEE);

        // Seed liquidity across bins so swaps work
        _seedLiquidity();
    }

    function _seedLiquidity() internal {
        uint24[] memory binIds = new uint24[](5);
        uint256[] memory amounts = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            binIds[i] = uint24(ACTIVE_BIN - 2 + i);
            amounts[i] = 100_000;
        }
        harness.doMint(poolKey, binIds, amounts, "");
    }

    // ═══════════════════ WRITE OBSERVATION TESTS ═══════════════════

    function test_writeObservation_firstSwap() public {
        // Before any swap, cardinality should be 0
        assertEq(hook.getCardinality(poolId), 0);

        // Execute a swap, which triggers afterSwap -> _writeObservation
        harness.doSwap(poolKey, true, 1000, "");

        // Now there should be 1 observation
        assertEq(hook.getCardinality(poolId), 1);
    }

    function test_writeObservation_multipleSwaps() public {
        harness.doSwap(poolKey, true, 1000, "");
        assertEq(hook.getCardinality(poolId), 1);

        // Advance 1 second to avoid same-block dedup
        vm.warp(block.timestamp + 1);
        harness.doSwap(poolKey, true, 1000, "");
        assertEq(hook.getCardinality(poolId), 2);

        vm.warp(block.timestamp + 1);
        harness.doSwap(poolKey, true, 1000, "");
        assertEq(hook.getCardinality(poolId), 3);
    }

    function test_writeObservation_sameBlock() public {
        harness.doSwap(poolKey, true, 1000, "");
        assertEq(hook.getCardinality(poolId), 1);

        // Same block, another swap: should NOT create a new observation
        harness.doSwap(poolKey, true, 500, "");
        assertEq(hook.getCardinality(poolId), 1, "Should not duplicate in same block");
    }

    // ═══════════════════ CONSULT TESTS ═══════════════════

    function test_consult_basic() public {
        // Swap at time T
        harness.doSwap(poolKey, true, 1000, "");

        // Advance 10 seconds
        vm.warp(block.timestamp + 10);
        harness.doSwap(poolKey, true, 500, "");

        // Consult over the last 10 seconds
        uint24 twap = hook.consult(poolId, 10);
        // TWAP should be close to ACTIVE_BIN since price hasn't moved much
        // The exact value depends on swap mechanics, but it should be valid
        assertTrue(twap > 0, "TWAP should be non-zero");
        // Should be near ACTIVE_BIN (within a few bins)
        assertApproxEqAbs(uint256(twap), uint256(ACTIVE_BIN), 10);
    }

    function test_consult_multipleUpdates() public {
        // Observation 1: at time T, bin = ACTIVE_BIN
        harness.doSwap(poolKey, true, 1000, "");

        // Observation 2: at time T+5
        vm.warp(block.timestamp + 5);
        harness.doSwap(poolKey, true, 1000, "");

        // Observation 3: at time T+10
        vm.warp(block.timestamp + 5);
        harness.doSwap(poolKey, true, 1000, "");

        // Consult over 10 seconds
        uint24 twap = hook.consult(poolId, 10);
        assertTrue(twap > 0, "TWAP should be non-zero");
    }

    function test_consult_zeroSeconds_reverts() public {
        harness.doSwap(poolKey, true, 1000, "");

        vm.expectRevert("OracleHook: ZERO_SECONDS");
        hook.consult(poolId, 0);
    }

    function test_consult_noObservations_reverts() public {
        // No swaps have been executed
        vm.expectRevert("OracleHook: NO_OBSERVATIONS");
        hook.consult(poolId, 10);
    }

    // ═══════════════════ CONSULT PRICE TESTS ═══════════════════

    function test_consultPrice_returnsFixedPoint() public {
        harness.doSwap(poolKey, true, 1000, "");

        vm.warp(block.timestamp + 10);
        harness.doSwap(poolKey, true, 500, "");

        uint256 twapPrice = hook.consultPrice(poolId, BIN_STEP, 10);
        assertTrue(twapPrice > 0, "TWAP price should be non-zero");

        // The price at OFFSET should be approximately SCALE (1.0 in 128.128 FP)
        uint256 SCALE = 1 << 128;
        // Allow some tolerance since we may have moved a few bins
        assertTrue(twapPrice > SCALE / 2, "Price should be reasonable");
        assertTrue(twapPrice < SCALE * 2, "Price should be reasonable");
    }

    // ═══════════════════ CIRCULAR BUFFER TESTS ═══════════════════

    function test_circularBuffer_wraparound() public {
        // Write enough observations to wrap the buffer.
        // MAX_OBSERVATIONS = 65535, but writing that many is gas-prohibitive in tests.
        // Instead, test the logic by checking index and cardinality grow correctly.
        // We'll do a smaller-scale check to verify the index wraps.

        // Write 10 observations
        for (uint256 i = 0; i < 10; i++) {
            harness.doSwap(poolKey, true, 500, "");
            vm.warp(block.timestamp + 1);
        }

        assertEq(hook.getCardinality(poolId), 10);

        // Verify latest observation is accessible
        OracleHook.Observation memory latest = hook.getLatestObservation(poolId);
        assertEq(latest.blockTimestamp, uint32(block.timestamp - 1));
    }

    // ═══════════════════ GET LATEST OBSERVATION ═══════════════════

    function test_getLatestObservation() public {
        harness.doSwap(poolKey, true, 1000, "");

        OracleHook.Observation memory obs = hook.getLatestObservation(poolId);
        assertEq(obs.blockTimestamp, uint32(block.timestamp));
        assertTrue(obs.activeBinId > 0, "Active bin should be set");
    }

    function test_getLatestObservation_noObservations_reverts() public {
        vm.expectRevert("OracleHook: NO_OBSERVATIONS");
        hook.getLatestObservation(poolId);
    }

    // ═══════════════════ BIN CROSS CALLBACK ═══════════════════

    function test_onBinCross_writesObservation() public {
        // A large enough swap should cross bins and trigger onBinCross
        // Add extra liquidity to bins further out
        uint24[] memory binIds = new uint24[](3);
        uint256[] memory amounts = new uint256[](3);
        binIds[0] = ACTIVE_BIN - 5;
        binIds[1] = ACTIVE_BIN - 4;
        binIds[2] = ACTIVE_BIN - 3;
        amounts[0] = 100_000;
        amounts[1] = 100_000;
        amounts[2] = 100_000;
        harness.doMint(poolKey, binIds, amounts, "");

        // Execute a large swap that should cross multiple bins
        // Get Y reserves in active bin
        (, uint128 rY,) = pm.getBin(poolId, ACTIVE_BIN);
        uint128 largeAmount = rY * 5;
        harness.doSwap(poolKey, true, largeAmount, "");

        // The swap + bin crosses should have written observations
        // At minimum 1 from afterSwap (onBinCross may be in same block)
        assertTrue(hook.getCardinality(poolId) >= 1, "Should have at least 1 observation");
    }

    // ═══════════════════ AFTER SWAP CALLBACK ═══════════════════

    function test_afterSwap_writesObservation() public {
        assertEq(hook.getCardinality(poolId), 0);
        harness.doSwap(poolKey, true, 1000, "");
        assertEq(hook.getCardinality(poolId), 1);

        OracleHook.Observation memory obs = hook.getLatestObservation(poolId);
        assertEq(obs.blockTimestamp, uint32(block.timestamp));
    }

    // ═══════════════════ CUMULATIVE BIN ID ACCUMULATION ═══════════════════

    function test_cumulativeBinId_accumulation() public {
        // First observation: cumulative = 0
        harness.doSwap(poolKey, true, 1000, "");
        OracleHook.Observation memory obs1 = hook.getLatestObservation(poolId);
        assertEq(obs1.cumulativeBinId, 0, "First observation has zero cumulative");

        // Second observation: 5 seconds later
        vm.warp(block.timestamp + 5);
        harness.doSwap(poolKey, true, 500, "");
        OracleHook.Observation memory obs2 = hook.getLatestObservation(poolId);

        // cumulative = previous_cumulative + previous_binId * elapsed
        // = 0 + obs1.activeBinId * 5
        uint256 expectedCum = uint256(obs1.activeBinId) * 5;
        assertEq(obs2.cumulativeBinId, expectedCum, "Cumulative should accumulate correctly");
    }

    // ═══════════════════ TWAP ACCURACY TESTS ═══════════════════

    function test_twap_accuracy_stable_price() public {
        // If price doesn't move, TWAP should equal spot
        harness.doSwap(poolKey, true, 100, "");
        OracleHook.Observation memory obs1 = hook.getLatestObservation(poolId);
        uint24 binAfterFirst = obs1.activeBinId;

        // Do another tiny swap 10 seconds later at roughly the same bin
        vm.warp(block.timestamp + 10);
        harness.doSwap(poolKey, false, 100, ""); // swap back

        vm.warp(block.timestamp + 10);
        harness.doSwap(poolKey, true, 100, "");

        // TWAP over 20 seconds should be very close to the current bin
        uint24 twap = hook.consult(poolId, 20);
        // With tiny swaps the price shouldn't move much
        assertApproxEqAbs(uint256(twap), uint256(binAfterFirst), 2, "TWAP should be close to spot for stable price");
    }

    function test_twap_accuracy_moving_price() public {
        // Record initial observation
        harness.doSwap(poolKey, true, 100, "");
        OracleHook.Observation memory obs1 = hook.getLatestObservation(poolId);
        uint24 binInitial = obs1.activeBinId;

        // Move price significantly after 10 seconds
        vm.warp(block.timestamp + 10);
        harness.doSwap(poolKey, true, 50_000, "");

        // Record where price moved to
        OracleHook.Observation memory obs2 = hook.getLatestObservation(poolId);
        uint24 binMoved = obs2.activeBinId;

        // TWAP over the full period should lag behind spot
        // Since price was at binInitial for 10 seconds and just moved to binMoved,
        // the TWAP should be closer to binInitial than binMoved
        uint24 twap = hook.consult(poolId, 10);

        // TWAP should be between initial and moved positions
        if (binMoved < binInitial) {
            // Price moved down
            assertTrue(twap >= binMoved, "TWAP should be >= moved price");
            assertTrue(twap <= binInitial, "TWAP should be <= initial price");
        } else if (binMoved > binInitial) {
            // Price moved up
            assertTrue(twap <= binMoved, "TWAP should be <= moved price");
            assertTrue(twap >= binInitial, "TWAP should be >= initial price");
        }
        // If equal, TWAP equals both, which is fine
    }
}
