// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {
    NotLocked,
    AlreadyLocked,
    ContractPaused,
    NotGovernance,
    ZeroAddress,
    InvalidBaseFee,
    PoolAlreadyInitialized,
    PoolNotInitialized,
    PoolNotFound,
    ZeroAmount,
    ProtocolFeeTooHigh,
    InvalidArrays,
    DeltaOverrideExceeded,
    HookNotApproved
} from "../src/interfaces/Errors.sol";
import "../src/core/PoolManager.sol";
import "../src/interfaces/IPoolManager.sol";
import "../src/interfaces/ILockCallback.sol";
import "../src/interfaces/IHook.sol";
import "../src/interfaces/Types.sol";
import "../src/libraries/PoolKeyLib.sol";
import "../src/libraries/BinMath.sol";
import {HookRegistry} from "../src/hooks/HookRegistry.sol";

// ═══════════════════ MOCK ERC20 ═══════════════════

contract MockERC20 {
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

/// @dev A test contract that implements ILockCallback for testing PoolManager operations.
contract LockCallbackHarness is ILockCallback {
    PoolManager public pm;

    // Stored params for the callback
    bytes public storedData;
    address public tokenX;
    address public tokenY;

    constructor(PoolManager _pm) {
        pm = _pm;
    }

    function setTokens(address _tokenX, address _tokenY) external {
        tokenX = _tokenX;
        tokenY = _tokenY;
    }

    // ── Swap ──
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

    // ── Mint ──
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

    // ── Burn ──
    function doBurn(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external returns (int128 deltaX, int128 deltaY) {
        bytes memory data = abi.encode(uint8(3), abi.encode(key, binIds, amounts, hookData));
        bytes memory result = pm.lock(data);
        return abi.decode(result, (int128, int128));
    }

    function lockCallback(bytes calldata data) external override returns (bytes memory) {
        require(msg.sender == address(pm), "Not PM");

        (uint8 op, bytes memory opData) = abi.decode(data, (uint8, bytes));

        if (op == 1) {
            // Swap
            (PoolKey memory key, bool swapForY, uint128 amountIn, bytes memory hookData) =
                abi.decode(opData, (PoolKey, bool, uint128, bytes));

            (int128 deltaX, int128 deltaY) = pm.swap(key, swapForY, amountIn, hookData);

            // Settle positive deltas (we owe tokens to PM)
            if (deltaX > 0) {
                // Transfer tokenX to PM
                MockERC20(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                MockERC20(key.tokenY).transfer(address(pm), uint128(deltaY));
                pm.settle(key.tokenY);
            }
            // Take negative deltas (PM owes us tokens)
            if (deltaX < 0) {
                pm.take(key.tokenX, address(this), uint128(-deltaX));
            }
            if (deltaY < 0) {
                pm.take(key.tokenY, address(this), uint128(-deltaY));
            }

            return abi.encode(deltaX, deltaY);
        } else if (op == 2) {
            // Mint
            (PoolKey memory key, uint24[] memory binIds, uint256[] memory amounts, bytes memory hookData) =
                abi.decode(opData, (PoolKey, uint24[], uint256[], bytes));

            (int128 deltaX, int128 deltaY) = pm.mint(key, binIds, amounts, hookData);

            // Settle: user must send tokens
            if (deltaX > 0) {
                MockERC20(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                MockERC20(key.tokenY).transfer(address(pm), uint128(deltaY));
                pm.settle(key.tokenY);
            }

            return abi.encode(deltaX, deltaY);
        } else if (op == 3) {
            // Burn
            (PoolKey memory key, uint24[] memory binIds, uint256[] memory amounts, bytes memory hookData) =
                abi.decode(opData, (PoolKey, uint24[], uint256[], bytes));

            (int128 deltaX, int128 deltaY) = pm.burn(key, binIds, amounts, hookData);

            // Take: PM owes us tokens
            if (deltaX < 0) {
                pm.take(key.tokenX, address(this), uint128(-deltaX));
            }
            if (deltaY < 0) {
                pm.take(key.tokenY, address(this), uint128(-deltaY));
            }

            return abi.encode(deltaX, deltaY);
        }

        revert("Unknown op");
    }
}

// ═══════════════════ MAIN TEST ═══════════════════

contract PoolManagerTest is Test {
    PoolManager pm;
    LockCallbackHarness harness;
    MockERC20 tokenA;
    MockERC20 tokenB;
    PoolKey poolKey;
    bytes32 poolId;

    uint24 constant OFFSET = 8_388_608;
    uint24 constant ACTIVE_BIN = OFFSET;
    uint24 constant BASE_FEE = 30; // 0.3%
    uint16 constant BIN_STEP = 10; // 0.1%

    address governance = address(0x600D);

    function setUp() public {
        // Deploy PoolManager with governance
        pm = new PoolManager(governance);

        // Deploy mock tokens (ensure tokenX < tokenY by address)
        tokenA = new MockERC20("Token A", "TKA");
        tokenB = new MockERC20("Token B", "TKB");

        // Ensure proper ordering
        if (address(tokenA) > address(tokenB)) {
            (tokenA, tokenB) = (tokenB, tokenA);
        }

        // Deploy harness
        harness = new LockCallbackHarness(pm);
        harness.setTokens(address(tokenA), address(tokenB));

        // Fund harness with tokens
        tokenA.mint(address(harness), 1_000_000 ether);
        tokenB.mint(address(harness), 1_000_000 ether);

        // Create pool key
        poolKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: address(0)
        });

        // Initialize pool
        poolId = pm.initialize(poolKey, ACTIVE_BIN, BASE_FEE);
    }

    // ═══════════════════ INITIALIZATION TESTS ═══════════════════

    function test_initialize_success() public view {
        (uint24 activeBin, uint24 baseFee, , bool initialized) = pm.getPool(poolId);
        assertEq(activeBin, ACTIVE_BIN);
        assertEq(baseFee, BASE_FEE);
        assertTrue(initialized);
    }

    function test_initialize_doubleInit_reverts() public {
        vm.expectRevert(PoolAlreadyInitialized.selector);
        pm.initialize(poolKey, ACTIVE_BIN, BASE_FEE);
    }

    function test_initialize_invalidBaseFee_reverts() public {
        PoolKey memory key2 = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: 20,
            hook: address(0)
        });
        vm.expectRevert(InvalidBaseFee.selector);
        pm.initialize(key2, ACTIVE_BIN, 0); // 0 is invalid

        vm.expectRevert(InvalidBaseFee.selector);
        pm.initialize(key2, ACTIVE_BIN, 10001); // > 10000 is invalid
    }

    function test_initialize_invalidTokenOrder_reverts() public {
        PoolKey memory key2 = PoolKey({
            tokenX: address(tokenB), // Wrong: tokenB > tokenA
            tokenY: address(tokenA),
            binStep: BIN_STEP,
            hook: address(0)
        });
        vm.expectRevert("PoolKeyLib: TOKENS_NOT_SORTED");
        pm.initialize(key2, ACTIVE_BIN, BASE_FEE);
    }

    function test_initialize_poolIdIsCorrect() public view {
        bytes32 expected = keccak256(abi.encode(poolKey));
        assertEq(poolId, expected);
    }

    // ═══════════════════ LOCK MECHANISM TESTS ═══════════════════

    function test_lock_noNestedLocks() public {
        // The harness already tests lock works; test that direct calls outside lock revert
        vm.expectRevert(NotLocked.selector);
        pm.swap(poolKey, true, 1000, "");
    }

    function test_lock_nestedLock_reverts() public {
        // Create a harness that tries to re-enter lock
        ReenterLockHarness reenterHarness = new ReenterLockHarness(pm);
        vm.expectRevert(AlreadyLocked.selector);
        reenterHarness.tryReenterLock();
    }

    function test_settle_nothingToSettle_reverts() public {
        // Try to settle outside of lock
        vm.expectRevert(NotLocked.selector);
        pm.settle(address(tokenA));
    }

    // ═══════════════════ MINT TESTS ═══════════════════

    function test_mint_singleBin_aboveActive() public {
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN + 5;
        amounts[0] = 10_000;

        (int128 dX, int128 dY) = harness.doMint(poolKey, binIds, amounts, "");

        assertGt(dX, 0, "Should require X tokens above active bin");
        assertEq(dY, 0, "Should NOT require Y tokens above active bin");

        // Check bin state
        (uint128 rX, uint128 rY, uint256 supply) = pm.getBin(poolId, ACTIVE_BIN + 5);
        assertEq(rX, uint128(dX));
        assertEq(rY, 0);
        assertEq(supply, 10_000);
    }

    function test_mint_singleBin_belowActive() public {
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN - 5;
        amounts[0] = 10_000;

        (int128 dX, int128 dY) = harness.doMint(poolKey, binIds, amounts, "");

        assertEq(dX, 0, "Should NOT require X tokens below active bin");
        assertGt(dY, 0, "Should require Y tokens below active bin");
    }

    function test_mint_singleBin_activeBin() public {
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN;
        amounts[0] = 10_000;

        (int128 dX, int128 dY) = harness.doMint(poolKey, binIds, amounts, "");

        assertGt(dX, 0, "Should require X at active bin");
        assertGt(dY, 0, "Should require Y at active bin");
    }

    function test_mint_multipleBins() public {
        uint24[] memory binIds = new uint24[](3);
        uint256[] memory amounts = new uint256[](3);
        binIds[0] = ACTIVE_BIN - 2;
        binIds[1] = ACTIVE_BIN;
        binIds[2] = ACTIVE_BIN + 2;
        amounts[0] = 5_000;
        amounts[1] = 10_000;
        amounts[2] = 5_000;

        (int128 dX, int128 dY) = harness.doMint(poolKey, binIds, amounts, "");
        assertGt(dX, 0);
        assertGt(dY, 0);
    }

    function test_mint_emptyArrays_reverts() public {
        uint24[] memory binIds = new uint24[](0);
        uint256[] memory amounts = new uint256[](0);
        vm.expectRevert(InvalidArrays.selector);
        harness.doMint(poolKey, binIds, amounts, "");
    }

    function test_mint_notInitialized_reverts() public {
        PoolKey memory fakeKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: 50,
            hook: address(0)
        });
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN;
        amounts[0] = 10_000;

        vm.expectRevert(PoolNotInitialized.selector);
        harness.doMint(fakeKey, binIds, amounts, "");
    }

    // ═══════════════════ SWAP TESTS ═══════════════════

    function test_swap_xForY() public {
        // First add liquidity
        _addDefaultLiquidity();

        // Swap X for Y
        (int128 dX, int128 dY) = harness.doSwap(poolKey, true, 1000, "");

        assertGt(dX, 0, "Positive deltaX (user pays X)");
        assertLt(dY, 0, "Negative deltaY (user receives Y)");
    }

    function test_swap_yForX() public {
        _addDefaultLiquidity();

        (int128 dX, int128 dY) = harness.doSwap(poolKey, false, 1000, "");

        assertLt(dX, 0, "Negative deltaX (user receives X)");
        assertGt(dY, 0, "Positive deltaY (user pays Y)");
    }

    function test_swap_zeroAmount_reverts() public {
        _addDefaultLiquidity();
        vm.expectRevert(ZeroAmount.selector);
        harness.doSwap(poolKey, true, 0, "");
    }

    function test_swap_noLiquidity_reverts() public {
        // Pool initialized but no liquidity
        vm.expectRevert(); // BinEngine will revert
        harness.doSwap(poolKey, true, 1000, "");
    }

    function test_swap_updatesActiveBin() public {
        // Add liquidity to multiple bins
        uint24[] memory binIds = new uint24[](3);
        uint256[] memory amounts = new uint256[](3);
        binIds[0] = ACTIVE_BIN - 1;
        binIds[1] = ACTIVE_BIN;
        binIds[2] = ACTIVE_BIN + 1;
        amounts[0] = 50_000;
        amounts[1] = 50_000;
        amounts[2] = 50_000;
        harness.doMint(poolKey, binIds, amounts, "");

        // Get initial Y reserves in active bin
        (, uint128 rYBefore, ) = pm.getBin(poolId, ACTIVE_BIN);

        // Do a large swap that should cross bins
        uint128 largeAmount = rYBefore * 3;
        harness.doSwap(poolKey, true, largeAmount, "");

        // Active bin may have changed
        (uint24 newActiveBin, , , ) = pm.getPool(poolId);
        // It should have moved to a lower bin since we're selling X (pushing price down)
        assertTrue(newActiveBin <= ACTIVE_BIN, "Active bin should move left on X->Y swap");
    }

    // ═══════════════════ BURN TESTS ═══════════════════

    function test_burn_singleBin() public {
        // Mint first
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN + 3;
        amounts[0] = 10_000;
        harness.doMint(poolKey, binIds, amounts, "");

        // Burn half
        amounts[0] = 5_000;
        (int128 dX, int128 dY) = harness.doBurn(poolKey, binIds, amounts, "");

        assertLt(dX, 0, "Should receive X tokens back");
        // This bin is above active, so only X
        assertEq(dY, 0, "No Y in this bin");

        // Check remaining
        (, , uint256 supply) = pm.getBin(poolId, ACTIVE_BIN + 3);
        assertEq(supply, 5_000);
    }

    function test_burn_fullAmount() public {
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN + 3;
        amounts[0] = 10_000;
        harness.doMint(poolKey, binIds, amounts, "");

        // Burn all
        harness.doBurn(poolKey, binIds, amounts, "");

        (uint128 rX, uint128 rY, uint256 supply) = pm.getBin(poolId, ACTIVE_BIN + 3);
        assertEq(rX, 0);
        assertEq(rY, 0);
        assertEq(supply, 0);
    }

    // ═══════════════════ SETTLEMENT TESTS ═══════════════════

    function test_settlement_deltasNetToZero() public {
        // If settlement fails, lock() would revert. The fact that all the above tests
        // pass means settlement is working correctly. This test explicitly verifies
        // the flow works end-to-end.
        _addDefaultLiquidity();
        harness.doSwap(poolKey, true, 1000, "");
        // If we reach here, settlement succeeded
    }

    // ═══════════════════ GOVERNANCE TESTS ═══════════════════

    function test_setProtocolFee() public {
        vm.prank(governance);
        pm.setProtocolFee(1000); // 10% of swap fee
        assertEq(pm.globalProtocolFee(), 1000);
    }

    function test_setProtocolFee_tooHigh_reverts() public {
        vm.prank(governance);
        vm.expectRevert(ProtocolFeeTooHigh.selector);
        pm.setProtocolFee(2501);
    }

    function test_setProtocolFee_notGovernance_reverts() public {
        vm.expectRevert(NotGovernance.selector);
        pm.setProtocolFee(100);
    }

    function test_emergencyPause() public {
        vm.prank(governance);
        pm.emergencyPause();
        assertTrue(pm.paused());

        // Trying to initialize should fail
        PoolKey memory key2 = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: 50,
            hook: address(0)
        });
        vm.expectRevert(ContractPaused.selector);
        pm.initialize(key2, ACTIVE_BIN, BASE_FEE);
    }

    function test_unpause() public {
        vm.startPrank(governance);
        pm.emergencyPause();
        pm.unpause();
        vm.stopPrank();
        assertFalse(pm.paused());
    }

    function test_transferGovernance() public {
        address newGov = address(0xBEEF);
        vm.prank(governance);
        pm.transferGovernance(newGov);
        assertEq(pm.governance(), newGov);
    }

    function test_transferGovernance_toZero_reverts() public {
        vm.prank(governance);
        vm.expectRevert(ZeroAddress.selector);
        pm.transferGovernance(address(0));
    }

    // ═══════════════════ VIEW TESTS ═══════════════════

    function test_getPoolKey() public view {
        PoolKey memory key = pm.getPoolKey(poolId);
        assertEq(key.tokenX, address(tokenA));
        assertEq(key.tokenY, address(tokenB));
        assertEq(key.binStep, BIN_STEP);
        assertEq(key.hook, address(0));
    }

    function test_getPoolKey_notFound_reverts() public {
        vm.expectRevert(PoolNotFound.selector);
        pm.getPoolKey(bytes32(0));
    }

    function test_getBin_empty() public view {
        (uint128 rX, uint128 rY, uint256 supply) = pm.getBin(poolId, ACTIVE_BIN);
        assertEq(rX, 0);
        assertEq(rY, 0);
        assertEq(supply, 0);
    }

    // ═══════════════════ FULL LIFECYCLE ═══════════════════

    function test_fullLifecycle_mintSwapBurn() public {
        // 1. Mint liquidity across multiple bins
        uint24[] memory binIds = new uint24[](5);
        uint256[] memory amounts = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            binIds[i] = uint24(ACTIVE_BIN - 2 + i);
            amounts[i] = 20_000;
        }
        (int128 mintDX, int128 mintDY) = harness.doMint(poolKey, binIds, amounts, "");
        assertGt(mintDX, 0);
        assertGt(mintDY, 0);

        // 2. Swap X -> Y
        (int128 swapDX, int128 swapDY) = harness.doSwap(poolKey, true, 5_000, "");
        assertGt(swapDX, 0);
        assertLt(swapDY, 0);

        // 3. Swap Y -> X
        harness.doSwap(poolKey, false, 5_000, "");

        // 4. Burn all liquidity
        for (uint256 i = 0; i < 5; i++) {
            (, , uint256 supply) = pm.getBin(poolId, binIds[i]);
            amounts[i] = supply;
        }
        (int128 burnDX, int128 burnDY) = harness.doBurn(poolKey, binIds, amounts, "");
        assertLt(burnDX, 0, "Should receive X back");
        // Some bins might have 0 Y after swaps
    }

    // ═══════════════════ HELPERS ═══════════════════

    function _addDefaultLiquidity() internal {
        uint24[] memory binIds = new uint24[](3);
        uint256[] memory amounts = new uint256[](3);
        binIds[0] = ACTIVE_BIN - 1;
        binIds[1] = ACTIVE_BIN;
        binIds[2] = ACTIVE_BIN + 1;
        amounts[0] = 50_000;
        amounts[1] = 100_000;
        amounts[2] = 50_000;
        harness.doMint(poolKey, binIds, amounts, "");
    }

    // ═══════════════════ DELTA OVERRIDE LIMIT TEST ═══════════════════

    function test_initialize_tier2HookWithoutRegistry_reverts() public {
        // Tier 2 hook address: tier=2 (bits 13:12=10 → 0x2000) | beforeSwap (bit 9=1 → 0x0200)
        address tier2HookAddr = address(uint160(0x2200));

        PoolKey memory key = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: tier2HookAddr
        });

        // No HookRegistry set → should revert
        vm.expectRevert(HookNotApproved.selector);
        pm.initialize(key, ACTIVE_BIN, BASE_FEE);
    }

    function test_initialize_tier2HookWithRegistry_success() public {
        // Deploy and set HookRegistry
        HookRegistry registry = new HookRegistry(governance);
        vm.prank(governance);
        pm.setHookRegistry(IHookRegistry(address(registry)));

        // Tier 2 hook address
        address tier2HookAddr = address(uint160(0x2200));

        // Register hook in registry
        vm.prank(governance);
        registry.registerHook(tier2HookAddr, 2);

        // Advance past timelock and approve
        vm.warp(block.timestamp + 3 days);
        registry.approveHook(tier2HookAddr);

        PoolKey memory key = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: tier2HookAddr
        });

        // Should succeed now
        bytes32 pid = pm.initialize(key, ACTIVE_BIN, BASE_FEE);
        assertTrue(pid != bytes32(0));
    }

    function test_deltaOverride_exceedsLimit_reverts() public {
        // Setup HookRegistry and approve Tier 3 hook
        HookRegistry registry = new HookRegistry(governance);
        vm.prank(governance);
        pm.setHookRegistry(IHookRegistry(address(registry)));

        // Tier 3 hook address: tier=3 (0x3000) | afterSwap (0x0100) | afterSwapReturnDelta (0x0001) = 0x3101
        address tier3HookAddr = address(uint160(0x3101));
        Tier3HookMock mockImpl = new Tier3HookMock();
        vm.etch(tier3HookAddr, address(mockImpl).code);
        Tier3HookMock mock = Tier3HookMock(tier3HookAddr);

        // Register and approve hook in registry
        vm.prank(governance);
        registry.registerHook(tier3HookAddr, 3);
        vm.warp(block.timestamp + 3 days);
        registry.approveHook(tier3HookAddr);

        // Create pool with Tier 3 hook
        PoolKey memory key = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: tier3HookAddr
        });
        pm.initialize(key, ACTIVE_BIN, BASE_FEE);

        // Add liquidity so swap can execute
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN;
        amounts[0] = 1_000_000;
        harness.doMint(key, binIds, amounts, "");

        // Set delta override to 20% of expected output (exceeds 10% limit)
        mock.setDeltaOverride(int128(200_000));

        vm.expectRevert(DeltaOverrideExceeded.selector);
        harness.doSwap(key, true, 100, "");
    }
}

// ═══════════════════ TIER 3 HOOK MOCK ═══════════════════

contract Tier3HookMock is IHook {
    int128 public deltaOverride;

    function setDeltaOverride(int128 _delta) external {
        deltaOverride = _delta;
    }

    function afterSwap(address, PoolKey calldata, bool, uint128, uint128, uint24)
        external
        view
        returns (bytes4, int128)
    {
        return (IHook.afterSwap.selector, deltaOverride);
    }

    function beforeInitialize(address, PoolKey calldata, uint24) external pure returns (bytes4) {
        return IHook.beforeInitialize.selector;
    }

    function afterInitialize(address, PoolKey calldata, uint24) external pure returns (bytes4) {
        return IHook.afterInitialize.selector;
    }

    function beforeSwap(address, PoolKey calldata, bool, uint128, bytes calldata)
        external
        pure
        returns (bytes4, bool, uint24)
    {
        return (IHook.beforeSwap.selector, true, 0);
    }

    function beforeMint(address, PoolKey calldata, uint24[] calldata, uint256[] calldata, bytes calldata)
        external
        pure
        returns (bytes4, bool)
    {
        return (IHook.beforeMint.selector, true);
    }

    function afterMint(address, PoolKey calldata, uint24[] calldata, uint256[] calldata)
        external
        pure
        returns (bytes4)
    {
        return IHook.afterMint.selector;
    }

    function beforeBurn(address, PoolKey calldata, uint24[] calldata, uint256[] calldata, bytes calldata)
        external
        pure
        returns (bytes4, bool)
    {
        return (IHook.beforeBurn.selector, true);
    }

    function afterBurn(address, PoolKey calldata, uint24[] calldata, uint256[] calldata)
        external
        pure
        returns (bytes4)
    {
        return IHook.afterBurn.selector;
    }

    function onBinCross(PoolKey calldata, uint24, uint24, bool) external pure returns (bytes4) {
        return IHook.onBinCross.selector;
    }

    function getDynamicFee(PoolKey calldata, bool, uint128) external pure returns (uint24) {
        return 0;
    }
}

// ═══════════════════ RE-ENTRANT LOCK HARNESS ═══════════════════

contract ReenterLockHarness is ILockCallback {
    PoolManager public pm;
    bool public reenter;

    constructor(PoolManager _pm) {
        pm = _pm;
    }

    function tryReenterLock() external {
        reenter = true;
        pm.lock("");
    }

    function lockCallback(bytes calldata) external override returns (bytes memory) {
        if (reenter) {
            reenter = false;
            pm.lock(""); // This should revert with ALREADY_LOCKED
        }
        return "";
    }
}
