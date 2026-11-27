// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Expired} from "../src/interfaces/Errors.sol";
import "../src/core/PoolManager.sol";
import "../src/periphery/Router.sol";
import "../src/periphery/Quoter.sol";
import "../src/interfaces/IPoolManager.sol";
import "../src/interfaces/ILockCallback.sol";
import "../src/interfaces/Types.sol";
import "../src/libraries/PoolKeyLib.sol";
import "../src/libraries/BinMath.sol";
import {IBSHLPToken} from "../src/interfaces/IBSHLPToken.sol";

// ═══════════════════ MOCK ERC20 (same as PoolManager test) ═══════════════════

contract MockToken {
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

// ═══════════════════ SEED HARNESS ═══════════════════
/// @dev Simple lock callback to seed liquidity into pools for testing the Router.

contract SeedHarness is ILockCallback {
    PoolManager public pm;

    constructor(PoolManager _pm) {
        pm = _pm;
    }

    function seedLiquidity(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) external {
        bytes memory data = abi.encode(key, binIds, amounts);
        pm.lock(data);
    }

    function lockCallback(bytes calldata data) external override returns (bytes memory) {
        require(msg.sender == address(pm), "Not PM");

        (PoolKey memory key, uint24[] memory binIds, uint256[] memory amounts) =
            abi.decode(data, (PoolKey, uint24[], uint256[]));

        (int128 deltaX, int128 deltaY) = pm.mint(key, binIds, amounts, "");

        if (deltaX > 0) {
            MockToken(key.tokenX).transfer(address(pm), uint128(deltaX));
            pm.settle(key.tokenX);
        }
        if (deltaY > 0) {
            MockToken(key.tokenY).transfer(address(pm), uint128(deltaY));
            pm.settle(key.tokenY);
        }

        return "";
    }
}

// ═══════════════════ ROUTER TEST ═══════════════════

contract RouterTest is Test {
    PoolManager pm;
    Router router;
    Quoter quoter;
    SeedHarness seeder;
    MockToken tokenA;
    MockToken tokenB;
    PoolKey poolKey;
    bytes32 poolId;

    uint24 constant OFFSET = 8_388_608;
    uint24 constant ACTIVE_BIN = OFFSET;
    uint24 constant BASE_FEE = 30;
    uint16 constant BIN_STEP = 10;

    address user = address(0x1234);
    address governance = address(0x600D);

    function setUp() public {
        // Deploy
        pm = new PoolManager(governance);
        router = new Router(IPoolManager(address(pm)), address(0), IBSHLPToken(address(0)));
        quoter = new Quoter(IPoolManager(address(pm)));

        // Tokens
        tokenA = new MockToken("Token A", "TKA");
        tokenB = new MockToken("Token B", "TKB");
        if (address(tokenA) > address(tokenB)) {
            (tokenA, tokenB) = (tokenB, tokenA);
        }

        // Pool key
        poolKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: address(0)
        });

        // Initialize pool
        poolId = pm.initialize(poolKey, ACTIVE_BIN, BASE_FEE);

        // Seeder: fund and seed liquidity
        seeder = new SeedHarness(pm);
        tokenA.mint(address(seeder), 1_000_000 ether);
        tokenB.mint(address(seeder), 1_000_000 ether);

        _seedDefaultLiquidity();

        // Fund user
        tokenA.mint(user, 100_000 ether);
        tokenB.mint(user, 100_000 ether);

        // User approves router
        vm.startPrank(user);
        tokenA.approve(address(router), type(uint256).max);
        tokenB.approve(address(router), type(uint256).max);
        vm.stopPrank();
    }

    // ═══════════════════ QUOTER TESTS ═══════════════════

    function test_quoter_quoteSwap_xForY() public view {
        (uint128 amountOut, uint24 binsCrossed, uint128 fee) = quoter.quoteSwap(
            poolKey, true, 1000
        );
        assertGt(amountOut, 0, "Should quote non-zero output");
        assertGt(fee, 0, "Should have non-zero fee");
    }

    function test_quoter_quoteSwap_yForX() public view {
        (uint128 amountOut, , ) = quoter.quoteSwap(poolKey, false, 1000);
        assertGt(amountOut, 0);
    }

    function test_quoter_quoteSwap_zeroAmount_reverts() public {
        vm.expectRevert("Quoter: ZERO_AMOUNT");
        quoter.quoteSwap(poolKey, true, 0);
    }

    function test_quoter_quoteMint() public view {
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN + 1;
        amounts[0] = 10_000;

        (uint128 reqX, uint128 reqY) = quoter.quoteMint(poolKey, binIds, amounts);
        assertGt(reqX, 0, "Above active bin should require X");
        assertEq(reqY, 0, "Above active bin should not require Y");
    }

    function test_quoter_quoteMint_belowActive() public view {
        uint24[] memory binIds = new uint24[](1);
        uint256[] memory amounts = new uint256[](1);
        binIds[0] = ACTIVE_BIN - 1;
        amounts[0] = 10_000;

        (uint128 reqX, uint128 reqY) = quoter.quoteMint(poolKey, binIds, amounts);
        assertEq(reqX, 0, "Below active bin should not require X");
        assertGt(reqY, 0, "Below active bin should require Y");
    }

    function test_quoter_quoteMint_notInitialized_reverts() public {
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

        vm.expectRevert("Quoter: POOL_NOT_INITIALIZED");
        quoter.quoteMint(fakeKey, binIds, amounts);
    }

    // ═══════════════════ ROUTER: BASIC INSTANTIATION ═══════════════════

    function test_router_poolManagerAddress() public view {
        assertEq(address(router.poolManager()), address(pm));
    }

    function test_router_quoter_poolManagerAddress() public view {
        assertEq(address(quoter.poolManager()), address(pm));
    }

    // ═══════════════════ ROUTER: DEADLINE CHECK ═══════════════════

    function test_router_swap_expired_reverts() public {
        PoolKey[] memory path = new PoolKey[](1);
        path[0] = poolKey;
        bool[] memory directions = new bool[](1);
        directions[0] = true;

        Router.SwapParams memory params = Router.SwapParams({
            path: path,
            swapForY: directions,
            amountIn: 1000,
            minAmountOut: 0,
            deadline: block.timestamp - 1, // expired
            hookData: ""
        });

        vm.prank(user);
        vm.expectRevert(Expired.selector);
        router.swap(params);
    }

    // ═══════════════════ HELPERS ═══════════════════

    function _seedDefaultLiquidity() internal {
        uint24[] memory binIds = new uint24[](5);
        uint256[] memory amounts = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            binIds[i] = uint24(ACTIVE_BIN - 2 + i);
            amounts[i] = 100_000;
        }
        seeder.seedLiquidity(poolKey, binIds, amounts);
    }
}
