// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/core/PoolManager.sol";
import "../src/interfaces/IPoolManager.sol";
import "../src/interfaces/ILockCallback.sol";
import "../src/interfaces/IHook.sol";
import "../src/interfaces/Types.sol";
import "../src/libraries/PoolKeyLib.sol";
import "../src/libraries/BinMath.sol";
import "../src/hooks/examples/LimitOrderHook.sol";

// ═══════════════════ MOCK ERC20 ═══════════════════

contract MockERC20LO {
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

/// @dev Test harness that implements ILockCallback for testing pool operations
///      with a hook attached.
contract LockCallbackHarnessLO is ILockCallback {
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
                MockERC20LO(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                MockERC20LO(key.tokenY).transfer(address(pm), uint128(deltaY));
                pm.settle(key.tokenY);
            }
            if (deltaX < 0) {
                pm.take(key.tokenX, address(this), uint128(-deltaX));
            }
            if (deltaY < 0) {
                pm.take(key.tokenY, address(this), uint128(-deltaY));
            }

            return abi.encode(deltaX, deltaY);
        } else if (op == 2) {
            (PoolKey memory key, uint24[] memory binIds, uint256[] memory amounts, bytes memory hookData) =
                abi.decode(opData, (PoolKey, uint24[], uint256[], bytes));

            (int128 deltaX, int128 deltaY) = pm.mint(key, binIds, amounts, hookData);

            if (deltaX > 0) {
                MockERC20LO(key.tokenX).transfer(address(pm), uint128(deltaX));
                pm.settle(key.tokenX);
            }
            if (deltaY > 0) {
                MockERC20LO(key.tokenY).transfer(address(pm), uint128(deltaY));
                pm.settle(key.tokenY);
            }

            return abi.encode(deltaX, deltaY);
        }

        revert("Unknown op");
    }
}

// ═══════════════════ MAIN TEST ═══════════════════

contract LimitOrderHookTest is Test {
    using PoolKeyLib for PoolKey;

    PoolManager pm;
    LockCallbackHarnessLO harness;
    LimitOrderHook hook;
    MockERC20LO tokenA;
    MockERC20LO tokenB;
    PoolKey poolKey;
    bytes32 poolId;

    uint24 constant OFFSET = 8_388_608;
    uint24 constant ACTIVE_BIN = OFFSET;
    uint24 constant BASE_FEE = 30;
    uint16 constant BIN_STEP = 10;

    address governance = address(0x600D);
    address user1 = address(0xBEEF);
    address user2 = address(0xCAFE);

    /// @dev Helper to construct a hook address with specific last 14 bits.
    ///      LimitOrderHook only needs onBinCross (bit 7, Tier 0).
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
        tokenA = new MockERC20LO("Token A", "TKA");
        tokenB = new MockERC20LO("Token B", "TKB");
        if (address(tokenA) > address(tokenB)) {
            (tokenA, tokenB) = (tokenB, tokenA);
        }

        // Deploy harness
        harness = new LockCallbackHarnessLO(pm);

        // Fund harness with tokens
        tokenA.mint(address(harness), 1_000_000 ether);
        tokenB.mint(address(harness), 1_000_000 ether);

        // Deploy hook at an address with the correct flag bits.
        // Tier 0 + onBinCross = 0x0080
        address hookAddr = _makeHookAddress(0x0080);
        hook = new LimitOrderHook(IPoolManager(address(pm)));
        // Use vm.etch to place the hook bytecode at the flagged address
        vm.etch(hookAddr, address(hook).code);
        hook = LimitOrderHook(hookAddr);

        // We need to re-initialize the hook's immutable poolManager reference.
        // Since vm.etch copies code but immutables are in the bytecode, we need to
        // deploy the hook directly using CREATE2 or use a different approach.
        // Actually, vm.etch copies the runtime bytecode which includes immutables.
        // So the poolManager immutable is already set correctly.

        // Create pool key with hook
        poolKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: address(hook)
        });

        // Initialize pool
        poolId = pm.initialize(poolKey, ACTIVE_BIN, BASE_FEE);

        // Add liquidity to the pool so swaps can cross bins
        _addLiquidity();

        // Fund users
        tokenA.mint(user1, 1_000_000 ether);
        tokenB.mint(user1, 1_000_000 ether);
        tokenA.mint(user2, 1_000_000 ether);
        tokenB.mint(user2, 1_000_000 ether);

        // Fund the hook contract with output tokens so claims can be fulfilled.
        // In a real system, the hook would perform the actual swap; for testing
        // we simply fund it so that token transfers in claimOrder succeed.
        tokenA.mint(address(hook), 1_000_000 ether);
        tokenB.mint(address(hook), 1_000_000 ether);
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

    // ═══════════════════ PLACE ORDER TESTS ═══════════════════

    function test_placeOrder_success() public {
        uint24 targetBin = ACTIVE_BIN + 5;
        uint128 amount = 1000;

        vm.startPrank(user1);
        tokenA.approve(address(hook), amount);
        uint256 orderId = hook.placeOrder(poolKey, targetBin, amount, true);
        vm.stopPrank();

        assertEq(orderId, 0, "First order should be ID 0");
        assertEq(hook.nextOrderId(), 1, "Next ID should be 1");

        // Check order data
        LimitOrderHook.LimitOrder memory order = hook.getOrder(orderId);
        assertEq(order.owner, user1);
        assertEq(order.amountIn, amount);
        assertEq(order.amountFilled, 0);
        assertTrue(order.swapForY);
        assertFalse(order.filled);
        assertFalse(order.claimed);

        // Check tokens were transferred from user to hook
        // (user1 started with 1_000_000 ether and spent 1000)
        assertEq(tokenA.balanceOf(user1), 1_000_000 ether - amount);
    }

    function test_placeOrder_zeroAmount_reverts() public {
        vm.startPrank(user1);
        vm.expectRevert("LimitOrder: ZERO_AMOUNT");
        hook.placeOrder(poolKey, ACTIVE_BIN + 5, 0, true);
        vm.stopPrank();
    }

    function test_placeOrder_wrongDirection_reverts() public {
        // swapForY but target below active bin
        vm.startPrank(user1);
        tokenA.approve(address(hook), 1000);
        vm.expectRevert("LimitOrder: TARGET_BELOW_PRICE");
        hook.placeOrder(poolKey, ACTIVE_BIN - 1, 1000, true);
        vm.stopPrank();

        // !swapForY but target above active bin
        vm.startPrank(user1);
        tokenB.approve(address(hook), 1000);
        vm.expectRevert("LimitOrder: TARGET_ABOVE_PRICE");
        hook.placeOrder(poolKey, ACTIVE_BIN + 1, 1000, false);
        vm.stopPrank();
    }

    // ═══════════════════ CLAIM ORDER TESTS ═══════════════════

    function test_claimOrder_success() public {
        // Place order
        uint24 targetBin = ACTIVE_BIN + 5;
        uint128 amount = 1000;

        vm.startPrank(user1);
        tokenA.approve(address(hook), amount);
        uint256 orderId = hook.placeOrder(poolKey, targetBin, amount, true);
        vm.stopPrank();

        // Simulate fill: call onBinCross directly from PoolManager
        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, targetBin, true);

        // Verify filled
        LimitOrderHook.LimitOrder memory order = hook.getOrder(orderId);
        assertTrue(order.filled, "Order should be filled");
        assertGt(order.amountFilled, 0, "Fill amount should be > 0");

        // Claim
        uint256 balBefore = tokenB.balanceOf(user1);
        vm.prank(user1);
        hook.claimOrder(orderId, poolKey);

        uint256 balAfter = tokenB.balanceOf(user1);
        assertEq(balAfter - balBefore, order.amountFilled, "Should receive amountFilled");

        // Verify claimed
        order = hook.getOrder(orderId);
        assertTrue(order.claimed);
    }

    function test_claimOrder_notOwner_reverts() public {
        // Place order as user1
        vm.startPrank(user1);
        tokenA.approve(address(hook), 1000);
        uint256 orderId = hook.placeOrder(poolKey, ACTIVE_BIN + 5, 1000, true);
        vm.stopPrank();

        // Fill it
        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, ACTIVE_BIN + 5, true);

        // Try to claim as user2
        vm.prank(user2);
        vm.expectRevert("LimitOrder: NOT_OWNER");
        hook.claimOrder(orderId, poolKey);
    }

    function test_claimOrder_notFilled_reverts() public {
        vm.startPrank(user1);
        tokenA.approve(address(hook), 1000);
        uint256 orderId = hook.placeOrder(poolKey, ACTIVE_BIN + 5, 1000, true);
        vm.stopPrank();

        // Try to claim without fill
        vm.prank(user1);
        vm.expectRevert("LimitOrder: NOT_FILLED");
        hook.claimOrder(orderId, poolKey);
    }

    function test_claimOrder_alreadyClaimed_reverts() public {
        // Place and fill
        vm.startPrank(user1);
        tokenA.approve(address(hook), 1000);
        uint256 orderId = hook.placeOrder(poolKey, ACTIVE_BIN + 5, 1000, true);
        vm.stopPrank();

        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, ACTIVE_BIN + 5, true);

        // Claim
        vm.prank(user1);
        hook.claimOrder(orderId, poolKey);

        // Try to claim again
        vm.prank(user1);
        vm.expectRevert("LimitOrder: ALREADY_CLAIMED");
        hook.claimOrder(orderId, poolKey);
    }

    // ═══════════════════ CANCEL ORDER TESTS ═══════════════════

    function test_cancelOrder_success() public {
        uint128 amount = 1000;

        vm.startPrank(user1);
        tokenA.approve(address(hook), amount);
        uint256 orderId = hook.placeOrder(poolKey, ACTIVE_BIN + 5, amount, true);
        vm.stopPrank();

        uint256 balBefore = tokenA.balanceOf(user1);

        vm.prank(user1);
        hook.cancelOrder(orderId, poolKey);

        uint256 balAfter = tokenA.balanceOf(user1);
        assertEq(balAfter - balBefore, amount, "Should receive full refund");

        // Verify marked as claimed (prevents double-cancel)
        LimitOrderHook.LimitOrder memory order = hook.getOrder(orderId);
        assertTrue(order.claimed);
        assertFalse(order.filled);
    }

    function test_cancelOrder_alreadyFilled_reverts() public {
        vm.startPrank(user1);
        tokenA.approve(address(hook), 1000);
        uint256 orderId = hook.placeOrder(poolKey, ACTIVE_BIN + 5, 1000, true);
        vm.stopPrank();

        // Fill the order
        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, ACTIVE_BIN + 5, true);

        // Try to cancel
        vm.prank(user1);
        vm.expectRevert("LimitOrder: ALREADY_FILLED");
        hook.cancelOrder(orderId, poolKey);
    }

    // ═══════════════════ ON BIN CROSS TESTS ═══════════════════

    function test_onBinCross_fillsMatchingOrders() public {
        uint24 targetBin = ACTIVE_BIN + 5;

        vm.startPrank(user1);
        tokenA.approve(address(hook), 1000);
        uint256 orderId = hook.placeOrder(poolKey, targetBin, 1000, true);
        vm.stopPrank();

        // Cross to target bin with direction=true (price moving up)
        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, targetBin, true);

        LimitOrderHook.LimitOrder memory order = hook.getOrder(orderId);
        assertTrue(order.filled, "swapForY order should be filled when price moves up");
        assertGt(order.amountFilled, 0, "Fill amount should be calculated");
    }

    function test_onBinCross_ignoresWrongDirection() public {
        uint24 targetBin = ACTIVE_BIN + 5;

        // Place a swapForY order (fills on price UP)
        vm.startPrank(user1);
        tokenA.approve(address(hook), 1000);
        uint256 orderId = hook.placeOrder(poolKey, targetBin, 1000, true);
        vm.stopPrank();

        // Cross with direction=false (price moving DOWN) -- wrong direction
        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, targetBin, false);

        LimitOrderHook.LimitOrder memory order = hook.getOrder(orderId);
        assertFalse(order.filled, "Order should NOT be filled with wrong direction");
    }

    function test_onBinCross_multipleOrders() public {
        uint24 targetBin = ACTIVE_BIN + 5;

        // Place two orders at the same bin
        vm.startPrank(user1);
        tokenA.approve(address(hook), 2000);
        uint256 orderId1 = hook.placeOrder(poolKey, targetBin, 1000, true);
        uint256 orderId2 = hook.placeOrder(poolKey, targetBin, 500, true);
        vm.stopPrank();

        // Cross bin
        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, targetBin, true);

        LimitOrderHook.LimitOrder memory order1 = hook.getOrder(orderId1);
        LimitOrderHook.LimitOrder memory order2 = hook.getOrder(orderId2);
        assertTrue(order1.filled, "Order 1 should be filled");
        assertTrue(order2.filled, "Order 2 should be filled");
        assertGt(order1.amountFilled, 0);
        assertGt(order2.amountFilled, 0);
    }

    // ═══════════════════ VIEW FUNCTION TESTS ═══════════════════

    function test_getOrder_returnsCorrectData() public {
        vm.startPrank(user1);
        tokenA.approve(address(hook), 1000);
        uint256 orderId = hook.placeOrder(poolKey, ACTIVE_BIN + 5, 1000, true);
        vm.stopPrank();

        LimitOrderHook.LimitOrder memory order = hook.getOrder(orderId);
        assertEq(order.owner, user1);
        assertEq(order.amountIn, 1000);
        assertEq(order.amountFilled, 0);
        assertTrue(order.swapForY);
        assertFalse(order.filled);
        assertFalse(order.claimed);
    }

    function test_getOrdersAtBin_returnsIds() public {
        uint24 targetBin = ACTIVE_BIN + 5;

        vm.startPrank(user1);
        tokenA.approve(address(hook), 3000);
        hook.placeOrder(poolKey, targetBin, 1000, true);
        hook.placeOrder(poolKey, targetBin, 500, true);
        vm.stopPrank();

        uint256[] memory ids = hook.getOrdersAtBin(poolId, targetBin);
        assertEq(ids.length, 2, "Should have 2 orders at this bin");
        assertEq(ids[0], 0);
        assertEq(ids[1], 1);
    }

    // ═══════════════════ FULL LIFECYCLE TESTS ═══════════════════

    function test_fullLifecycle_placeAndFill() public {
        uint24 targetBin = ACTIVE_BIN + 5;
        uint128 amount = 5000;

        // 1. Place order
        vm.startPrank(user1);
        tokenA.approve(address(hook), amount);
        uint256 orderId = hook.placeOrder(poolKey, targetBin, amount, true);
        vm.stopPrank();

        // Verify tokens left user
        assertEq(tokenA.balanceOf(user1), 1_000_000 ether - amount);

        // 2. Bin cross fills the order
        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, targetBin, true);

        LimitOrderHook.LimitOrder memory order = hook.getOrder(orderId);
        assertTrue(order.filled);
        uint128 fillAmount = order.amountFilled;
        assertGt(fillAmount, 0);

        // 3. Claim output tokens
        uint256 balBefore = tokenB.balanceOf(user1);
        vm.prank(user1);
        hook.claimOrder(orderId, poolKey);

        assertEq(tokenB.balanceOf(user1) - balBefore, fillAmount);
    }

    function test_fullLifecycle_placeAndCancel() public {
        uint128 amount = 3000;

        // 1. Place order
        vm.startPrank(user1);
        tokenA.approve(address(hook), amount);
        uint256 orderId = hook.placeOrder(poolKey, ACTIVE_BIN + 5, amount, true);
        vm.stopPrank();

        assertEq(tokenA.balanceOf(user1), 1_000_000 ether - amount);

        // 2. Cancel order
        vm.prank(user1);
        hook.cancelOrder(orderId, poolKey);

        // 3. Verify full refund
        assertEq(tokenA.balanceOf(user1), 1_000_000 ether);

        // 4. Verify order state
        LimitOrderHook.LimitOrder memory order = hook.getOrder(orderId);
        assertFalse(order.filled);
        assertTrue(order.claimed);
    }

    // ═══════════════════ ACCESS CONTROL TESTS ═══════════════════

    function test_onlyPoolManager_reverts() public {
        // External call to onBinCross should revert
        vm.prank(user1);
        vm.expectRevert("BaseHook: NOT_POOL_MANAGER");
        hook.onBinCross(poolKey, ACTIVE_BIN, ACTIVE_BIN + 1, true);
    }

    // ═══════════════════ MULTIPLE POOLS TEST ═══════════════════

    function test_multiplePools() public {
        // Create a second pool with different binStep
        PoolKey memory poolKey2 = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: 20,
            hook: address(hook)
        });
        pm.initialize(poolKey2, ACTIVE_BIN, BASE_FEE);

        // Add liquidity to second pool
        {
            uint24[] memory binIds = new uint24[](3);
            uint256[] memory amounts = new uint256[](3);
            binIds[0] = ACTIVE_BIN - 1;
            binIds[1] = ACTIVE_BIN;
            binIds[2] = ACTIVE_BIN + 1;
            amounts[0] = 50_000;
            amounts[1] = 100_000;
            amounts[2] = 50_000;
            harness.doMint(poolKey2, binIds, amounts, "");
        }

        // Place orders in both pools
        vm.startPrank(user1);
        tokenA.approve(address(hook), 2000);
        uint256 orderId1 = hook.placeOrder(poolKey, ACTIVE_BIN + 5, 1000, true);
        uint256 orderId2 = hook.placeOrder(poolKey2, ACTIVE_BIN + 3, 1000, true);
        vm.stopPrank();

        // Fill only the first pool's order
        vm.prank(address(pm));
        hook.onBinCross(poolKey, ACTIVE_BIN, ACTIVE_BIN + 5, true);

        LimitOrderHook.LimitOrder memory order1 = hook.getOrder(orderId1);
        LimitOrderHook.LimitOrder memory order2 = hook.getOrder(orderId2);

        assertTrue(order1.filled, "Pool 1 order should be filled");
        assertFalse(order2.filled, "Pool 2 order should NOT be filled");
    }
}
