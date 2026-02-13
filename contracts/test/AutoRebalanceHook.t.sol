// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/core/PoolManager.sol";
import "../src/interfaces/IPoolManager.sol";
import "../src/interfaces/ILockCallback.sol";
import "../src/interfaces/IHook.sol";
import "../src/interfaces/Types.sol";
import "../src/libraries/PoolKeyLib.sol";
import "../src/hooks/examples/AutoRebalanceHook.sol";

// ═══════════════════ MOCK ERC20 ═══════════════════

contract MockERC20AR {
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

contract LockCallbackHarnessAR is ILockCallback {
    PoolManager public pm;

    constructor(PoolManager _pm) {
        pm = _pm;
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

        if (op == 2) {
            (PoolKey memory key, uint24[] memory binIds, uint256[] memory amounts, bytes memory hookData) =
                abi.decode(opData, (PoolKey, uint24[], uint256[], bytes));

            (int128 deltaX, int128 deltaY) = pm.mint(key, binIds, amounts, hookData);

            if (deltaX > 0) {
                MockERC20AR(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                MockERC20AR(key.tokenY).transfer(address(pm), uint128(deltaY));
                pm.settle(key.tokenY);
            }

            return abi.encode(deltaX, deltaY);
        }

        revert("Unknown op");
    }
}

// ═══════════════════ MAIN TEST ═══════════════════

contract AutoRebalanceHookTest is Test {
    using PoolKeyLib for PoolKey;

    PoolManager pm;
    LockCallbackHarnessAR harness;
    AutoRebalanceHook hook;
    MockERC20AR tokenA;
    MockERC20AR tokenB;
    PoolKey poolKey;
    bytes32 poolId;

    uint24 constant OFFSET = 8_388_608;
    uint24 constant ACTIVE_BIN = OFFSET;
    uint24 constant BASE_FEE = 30;
    uint16 constant BIN_STEP = 10;

    address governance = address(0x600D);
    address user1 = address(0xBEEF);
    address user2 = address(0xCAFE);

    /// @dev Construct a hook address with specific last 14 bits.
    ///      AutoRebalanceHook only needs onBinCross (bit 7, Tier 0).
    ///      Flags: Tier 0 (bits 13:12 = 00) | onBinCross (bit 7) = 0x0080
    function _makeHookAddress(uint16 flags14bit) internal pure returns (address) {
        uint160 val = uint160(flags14bit & 0x3FFF);
        val |= (uint160(0xDEAD) << 144);
        return address(val);
    }

    function setUp() public {
        // Deploy PoolManager
        pm = new PoolManager(governance);

        // Deploy mock tokens and ensure proper ordering
        tokenA = new MockERC20AR("Token A", "TKA");
        tokenB = new MockERC20AR("Token B", "TKB");
        if (address(tokenA) > address(tokenB)) {
            (tokenA, tokenB) = (tokenB, tokenA);
        }

        // Deploy harness
        harness = new LockCallbackHarnessAR(pm);

        // Fund harness
        tokenA.mint(address(harness), 1_000_000 ether);
        tokenB.mint(address(harness), 1_000_000 ether);

        // Deploy hook at an address with the correct flag bits.
        // Tier 0 + onBinCross = 0x0080
        address hookAddr = _makeHookAddress(0x0080);
        hook = new AutoRebalanceHook(IPoolManager(address(pm)));
        vm.etch(hookAddr, address(hook).code);
        hook = AutoRebalanceHook(hookAddr);

        // Create pool key with hook
        poolKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: address(hook)
        });

        // Initialize pool
        poolId = pm.initialize(poolKey, ACTIVE_BIN, BASE_FEE);

        // Add liquidity
        _addLiquidity();
    }

    function _addLiquidity() internal {
        uint24[] memory binIds = new uint24[](5);
        uint256[] memory amounts = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            binIds[i] = uint24(ACTIVE_BIN - 2 + i);
            amounts[i] = 100_000;
        }
        harness.doMint(poolKey, binIds, amounts, "");
    }

    // ═══════════════════ REGISTER TESTS ═══════════════════

    function test_register_success() public {
        vm.prank(user1);
        hook.register(poolId, ACTIVE_BIN - 10, ACTIVE_BIN + 10, 5);

        AutoRebalanceHook.RebalanceConfig memory config = hook.getConfig(user1, poolId);
        assertEq(config.lowerBinId, ACTIVE_BIN - 10);
        assertEq(config.upperBinId, ACTIVE_BIN + 10);
        assertEq(config.binThreshold, 5);
        assertEq(config.lastRebalanceBin, ACTIVE_BIN);
        assertTrue(config.active);

        assertEq(hook.getPoolUsersCount(poolId), 1);
    }

    function test_register_invalidRange_reverts() public {
        vm.prank(user1);
        vm.expectRevert("AutoRebalance: INVALID_RANGE");
        hook.register(poolId, ACTIVE_BIN + 10, ACTIVE_BIN - 10, 5);

        // Equal range
        vm.prank(user1);
        vm.expectRevert("AutoRebalance: INVALID_RANGE");
        hook.register(poolId, ACTIVE_BIN, ACTIVE_BIN, 5);
    }

    function test_register_zeroThreshold_reverts() public {
        vm.prank(user1);
        vm.expectRevert("AutoRebalance: ZERO_THRESHOLD");
        hook.register(poolId, ACTIVE_BIN - 10, ACTIVE_BIN + 10, 0);
    }

    // ═══════════════════ UNREGISTER TESTS ═══════════════════

    function test_unregister_success() public {
        vm.startPrank(user1);
        hook.register(poolId, ACTIVE_BIN - 10, ACTIVE_BIN + 10, 5);
        hook.unregister(poolId);
        vm.stopPrank();

        AutoRebalanceHook.RebalanceConfig memory config = hook.getConfig(user1, poolId);
        assertFalse(config.active);
    }

    function test_unregister_notRegistered_reverts() public {
        vm.prank(user1);
        vm.expectRevert("AutoRebalance: NOT_REGISTERED");
        hook.unregister(poolId);
    }

    // ═══════════════════ ON BIN CROSS TESTS ═══════════════════

    function test_onBinCross_emitsRebalanceNeeded() public {
        uint24 threshold = 5;

        vm.prank(user1);
        hook.register(poolId, ACTIVE_BIN - 10, ACTIVE_BIN + 10, threshold);

        // Simulate bin cross that exceeds threshold
        uint24 newBin = ACTIVE_BIN + threshold; // Exactly at threshold

        // Calculate expected suggested range
        uint24 rangeWidth = 20; // (ACTIVE_BIN + 10) - (ACTIVE_BIN - 10) = 20
        uint24 halfRange = rangeWidth / 2;
        uint24 suggestedLower = newBin - halfRange;
        uint24 suggestedUpper = newBin + halfRange;

        vm.expectEmit(true, true, false, true);
        emit AutoRebalanceHook.RebalanceNeeded(
            user1,
            poolId,
            newBin,
            ACTIVE_BIN,
            suggestedLower,
            suggestedUpper
        );

        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, newBin, true);
    }

    function test_onBinCross_noEmit_belowThreshold() public {
        uint24 threshold = 10;

        vm.prank(user1);
        hook.register(poolId, ACTIVE_BIN - 10, ACTIVE_BIN + 10, threshold);

        // Move by less than threshold (9 bins < 10 threshold)
        uint24 newBin = ACTIVE_BIN + (threshold - 1);

        // Record logs to check no RebalanceNeeded was emitted
        vm.recordLogs();

        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, newBin, true);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        // Check that no RebalanceNeeded event was emitted
        bytes32 rebalanceNeededSelector = keccak256("RebalanceNeeded(address,bytes32,uint24,uint24,uint24,uint24)");
        bool found = false;
        for (uint256 i = 0; i < entries.length; i++) {
            if (entries[i].topics.length > 0 && entries[i].topics[0] == rebalanceNeededSelector) {
                found = true;
                break;
            }
        }
        assertFalse(found, "RebalanceNeeded should NOT be emitted below threshold");
    }

    // ═══════════════════ NEEDS REBALANCE VIEW ═══════════════════

    function test_needsRebalance_view() public {
        vm.prank(user1);
        hook.register(poolId, ACTIVE_BIN - 10, ACTIVE_BIN + 10, 5);

        // At registration time, lastRebalanceBin = ACTIVE_BIN = current active bin
        // So movement is 0, which is < 5
        assertFalse(hook.needsRebalance(user1, poolId), "Should not need rebalance initially");

        // Not registered user
        assertFalse(hook.needsRebalance(user2, poolId), "Unregistered user should return false");
    }

    // ═══════════════════ MARK REBALANCED ═══════════════════

    function test_markRebalanced_resetsState() public {
        vm.prank(user1);
        hook.register(poolId, ACTIVE_BIN - 10, ACTIVE_BIN + 10, 5);

        // Mark rebalanced with new range
        uint24 newLower = ACTIVE_BIN - 5;
        uint24 newUpper = ACTIVE_BIN + 5;
        hook.markRebalanced(poolId, user1, newLower, newUpper);

        AutoRebalanceHook.RebalanceConfig memory config = hook.getConfig(user1, poolId);
        assertEq(config.lowerBinId, newLower);
        assertEq(config.upperBinId, newUpper);
        assertEq(config.lastRebalanceBin, ACTIVE_BIN);
        assertTrue(config.active);
    }

    // ═══════════════════ UPDATE THRESHOLD ═══════════════════

    function test_updateThreshold_success() public {
        vm.startPrank(user1);
        hook.register(poolId, ACTIVE_BIN - 10, ACTIVE_BIN + 10, 5);

        hook.updateThreshold(poolId, 15);
        vm.stopPrank();

        AutoRebalanceHook.RebalanceConfig memory config = hook.getConfig(user1, poolId);
        assertEq(config.binThreshold, 15);
    }

    // ═══════════════════ ACCESS CONTROL ═══════════════════

    function test_onlyPoolManager_onBinCross_reverts() public {
        vm.prank(user1);
        vm.expectRevert("BaseHook: NOT_POOL_MANAGER");
        hook.onBinCross(poolKey, ACTIVE_BIN, ACTIVE_BIN + 1, true);
    }
}
