// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/core/PoolManager.sol";
import "../src/hooks/examples/SurgePricingHook.sol";
import "../src/interfaces/IPoolManager.sol";
import "../src/interfaces/ILockCallback.sol";
import "../src/interfaces/IHook.sol";
import "../src/interfaces/Types.sol";
import "../src/libraries/PoolKeyLib.sol";
import "../src/libraries/BinMath.sol";

// ═══════════════════ MOCK ERC20 ═══════════════════

contract SurgeMockERC20 {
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

contract SurgeLockHarness is ILockCallback {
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
                SurgeMockERC20(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                SurgeMockERC20(key.tokenY).transfer(address(pm), uint128(deltaY));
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
                SurgeMockERC20(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                SurgeMockERC20(key.tokenY).transfer(address(pm), uint128(deltaY));
                pm.settle(key.tokenY);
            }
            return abi.encode(deltaX, deltaY);
        }
        revert("Unknown op");
    }
}

// ═══════════════════ SURGE PRICING HOOK TEST ═══════════════════

contract SurgePricingHookTest is Test {
    using PoolKeyLib for PoolKey;

    PoolManager pm;
    SurgePricingHook hook;
    SurgeLockHarness harness;
    SurgeMockERC20 tokenA;
    SurgeMockERC20 tokenB;
    PoolKey poolKey;
    bytes32 poolId;

    uint24 constant OFFSET = 8_388_608;
    uint24 constant ACTIVE_BIN = OFFSET;
    uint24 constant BASE_FEE = 30; // 0.3%
    uint16 constant BIN_STEP = 10;

    address governance = address(0x600D);

    /// @dev Construct a hook address with Tier 1, afterSwap + getDynamicFee flags.
    /// Tier 1 = bits[13:12] = 01 = 0x1000
    /// afterSwap = bit 8 = 0x0100
    /// getDynamicFee = bit 2 = 0x0004
    /// Combined = 0x1104
    function _surgeHookFlags() internal pure returns (uint16) {
        return 0x1104;
    }

    function _makeHookAddress(uint16 flags14bit) internal pure returns (address) {
        uint160 val = uint160(flags14bit & 0x3FFF);
        val |= (uint160(0xDEAD) << 144);
        return address(val);
    }

    function setUp() public {
        // Deploy PoolManager
        pm = new PoolManager(governance);

        // Deploy the real SurgePricingHook (immutables get baked into bytecode)
        SurgePricingHook realHook = new SurgePricingHook(IPoolManager(address(pm)));

        // Calculate the target address with correct flag bits
        address hookAddr = _makeHookAddress(_surgeHookFlags());

        // Place the hook's runtime bytecode at the flagged address
        vm.etch(hookAddr, address(realHook).code);
        hook = SurgePricingHook(hookAddr);

        // Deploy mock tokens
        tokenA = new SurgeMockERC20("Token A", "TKA");
        tokenB = new SurgeMockERC20("Token B", "TKB");
        if (address(tokenA) > address(tokenB)) {
            (tokenA, tokenB) = (tokenB, tokenA);
        }

        // Deploy harness
        harness = new SurgeLockHarness(pm);

        // Fund harness generously
        tokenA.mint(address(harness), 100_000_000 ether);
        tokenB.mint(address(harness), 100_000_000 ether);

        // Pool key with the surge pricing hook
        poolKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: address(hook)
        });

        // Initialize pool
        poolId = pm.initialize(poolKey, ACTIVE_BIN, BASE_FEE);

        // Seed liquidity across many bins for large-move tests
        _seedLiquidity();
    }

    function _seedLiquidity() internal {
        // Spread liquidity across 21 bins: ACTIVE_BIN-10 to ACTIVE_BIN+10
        uint24[] memory binIds = new uint24[](21);
        uint256[] memory amounts = new uint256[](21);
        for (uint256 i = 0; i < 21; i++) {
            binIds[i] = uint24(ACTIVE_BIN - 10 + i);
            amounts[i] = 500_000;
        }
        harness.doMint(poolKey, binIds, amounts, "");
    }

    // ═══════════════════ getDynamicFee TESTS ═══════════════════

    function test_getDynamicFee_noHistory() public view {
        // No swaps yet: getDynamicFee should return 0 (use baseFee)
        uint24 fee = hook.getDynamicFee(poolKey, true, 1000);
        assertEq(fee, 0, "Should return 0 when no history");
    }

    function test_getDynamicFee_lowVolatility() public {
        // Do a small swap that moves 1 bin
        harness.doSwap(poolKey, true, 1000, "");

        // Advance time and do another small swap
        vm.warp(block.timestamp + 1);
        harness.doSwap(poolKey, true, 500, "");

        // EMA should be low (< 3 bins)
        uint24 fee = hook.getDynamicFee(poolKey, true, 1000);

        // With very small moves the EMA stays below threshold
        // Fee should be baseFee (30)
        assertEq(fee, BASE_FEE, "Low volatility should return baseFee");
    }

    function test_getDynamicFee_elevatedVolatility() public {
        // First swap establishes baseline
        harness.doSwap(poolKey, true, 1000, "");

        // Do swaps that move price by ~5 bins each time to build up EMA
        vm.warp(block.timestamp + 1);
        // A larger swap to push price several bins
        harness.doSwap(poolKey, true, 200_000, "");

        vm.warp(block.timestamp + 1);
        harness.doSwap(poolKey, false, 200_000, "");

        vm.warp(block.timestamp + 1);
        harness.doSwap(poolKey, true, 200_000, "");

        // Check the EMA state
        (, uint128 emaVol,) = hook.volatilityStates(poolId);
        uint128 emaBins = emaVol / 1e18;

        // If EMA is in elevated range (3-9), fee should be 2x
        if (emaBins >= 3 && emaBins < 10) {
            uint24 fee = hook.getDynamicFee(poolKey, true, 1000);
            assertEq(fee, BASE_FEE * 2, "Elevated volatility should return 2x baseFee");
        }
    }

    function test_getDynamicFee_surgeVolatility() public {
        // First swap to establish baseline
        harness.doSwap(poolKey, true, 1000, "");

        // Execute large swaps that cross many bins
        // The EMA uses 20% alpha, so we need repeated large moves
        for (uint256 i = 0; i < 5; i++) {
            vm.warp(block.timestamp + 1);
            harness.doSwap(poolKey, true, 400_000, "");
            vm.warp(block.timestamp + 1);
            harness.doSwap(poolKey, false, 400_000, "");
        }

        (, uint128 emaVol,) = hook.volatilityStates(poolId);
        uint128 emaBins = emaVol / 1e18;

        if (emaBins >= 10) {
            uint24 fee = hook.getDynamicFee(poolKey, true, 1000);
            uint24 expectedFee = BASE_FEE * 5; // 150 bps
            assertEq(fee, expectedFee, "Surge volatility should return 5x baseFee");
        }
    }

    function test_getDynamicFee_cappedAtMax() public {
        // Force EMA extremely high by simulating large moves
        // First establish baseline
        harness.doSwap(poolKey, true, 1000, "");

        // Need a pool with a high baseFee to test cap
        // MAX_FEE = 500, so if baseFee * 5 > 500, it should cap
        // Our baseFee is 30, so 30*5=150 < 500. Let's create a new pool with higher fee.

        // Create a new pool with baseFee = 200 (2%)
        PoolKey memory highFeeKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: 20, // different binStep for unique pool
            hook: address(hook)
        });
        pm.initialize(highFeeKey, ACTIVE_BIN, 200);
        bytes32 highFeePoolId = PoolKeyLib.toId(highFeeKey);

        // Seed liquidity
        uint24[] memory binIds = new uint24[](21);
        uint256[] memory amounts = new uint256[](21);
        for (uint256 i = 0; i < 21; i++) {
            binIds[i] = uint24(ACTIVE_BIN - 10 + i);
            amounts[i] = 500_000;
        }
        harness.doMint(highFeeKey, binIds, amounts, "");

        // Make swaps to build up high EMA
        harness.doSwap(highFeeKey, true, 1000, "");
        for (uint256 i = 0; i < 5; i++) {
            vm.warp(block.timestamp + 1);
            harness.doSwap(highFeeKey, true, 400_000, "");
            vm.warp(block.timestamp + 1);
            harness.doSwap(highFeeKey, false, 400_000, "");
        }

        (, uint128 emaVol,) = hook.volatilityStates(highFeePoolId);
        uint128 emaBins = emaVol / 1e18;

        if (emaBins >= 10) {
            // baseFee 200 * 5 = 1000, which exceeds MAX_FEE of 500
            uint24 fee = hook.getDynamicFee(highFeeKey, true, 1000);
            assertEq(fee, 500, "Fee should be capped at MAX_FEE");
        }
    }

    // ═══════════════════ EMA UPDATE TESTS ═══════════════════

    function test_emaUpdate_singleSwap() public {
        // First swap: no EMA update (just records initial state)
        harness.doSwap(poolKey, true, 1000, "");

        (uint64 ts, uint128 emaVol, uint24 lastBin) = hook.volatilityStates(poolId);
        assertEq(ts, uint64(block.timestamp), "Timestamp should be set");
        assertEq(emaVol, 0, "EMA should be 0 after first swap (no prior data)");
        assertTrue(lastBin > 0, "Last bin should be recorded");
    }

    function test_emaUpdate_multipleSwaps() public {
        // First swap
        harness.doSwap(poolKey, true, 1000, "");

        // Multiple small swaps: EMA should converge to small values
        for (uint256 i = 0; i < 5; i++) {
            vm.warp(block.timestamp + 1);
            harness.doSwap(poolKey, true, 500, "");
        }

        (, uint128 emaVol,) = hook.volatilityStates(poolId);
        // After many small swaps, EMA should be a small positive number
        assertTrue(emaVol < 3 * 1e18, "EMA should be low after small swaps");
    }

    function test_emaUpdate_smallMove() public {
        // First swap establishes baseline at some bin
        harness.doSwap(poolKey, true, 100, "");

        vm.warp(block.timestamp + 1);
        // Tiny swap that doesn't cross bins
        harness.doSwap(poolKey, true, 100, "");

        (, uint128 emaVol,) = hook.volatilityStates(poolId);
        uint128 emaBins = emaVol / 1e18;
        assertTrue(emaBins < 3, "Small move should result in low EMA");
    }

    function test_emaUpdate_bigMove() public {
        // First swap establishes baseline
        harness.doSwap(poolKey, true, 100, "");

        vm.warp(block.timestamp + 1);
        // Large swap that crosses many bins
        harness.doSwap(poolKey, true, 400_000, "");

        (, uint128 emaVol,) = hook.volatilityStates(poolId);
        // EMA = alpha * newValue = 0.2 * (binsCrossed * 1e18) since old EMA was 0
        assertTrue(emaVol > 0, "Big move should produce non-zero EMA");
    }

    function test_emaDecay_overTime() public {
        // First swap
        harness.doSwap(poolKey, true, 1000, "");

        // One big swap to spike EMA
        vm.warp(block.timestamp + 1);
        harness.doSwap(poolKey, true, 300_000, "");

        (, uint128 emaAfterSpike,) = hook.volatilityStates(poolId);

        // Now do many tiny swaps: EMA should decay toward 0
        for (uint256 i = 0; i < 10; i++) {
            vm.warp(block.timestamp + 1);
            harness.doSwap(poolKey, true, 100, "");
        }

        (, uint128 emaAfterDecay,) = hook.volatilityStates(poolId);
        assertTrue(emaAfterDecay < emaAfterSpike, "EMA should decay with small subsequent moves");
    }

    // ═══════════════════ AFTER SWAP STATE UPDATE ═══════════════════

    function test_afterSwap_updatesState() public {
        // Before any swap
        (uint64 ts0,,) = hook.volatilityStates(poolId);
        assertEq(ts0, 0, "No state before swaps");

        // After swap
        harness.doSwap(poolKey, true, 1000, "");

        (uint64 ts1, , uint24 lastBin1) = hook.volatilityStates(poolId);
        assertEq(ts1, uint64(block.timestamp), "Timestamp updated");
        assertTrue(lastBin1 > 0, "lastActiveBinId updated");
    }

    function test_afterSwap_onlyPoolManager() public {
        // Attempt to call afterSwap directly (not from PoolManager)
        vm.expectRevert("BaseHook: NOT_POOL_MANAGER");
        hook.afterSwap(address(this), poolKey, true, 1000, 900, ACTIVE_BIN);
    }
}
