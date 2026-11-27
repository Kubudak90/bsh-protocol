// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Expired} from "../src/interfaces/Errors.sol";
import {PoolManager} from "../src/core/PoolManager.sol";
import {PositionManager} from "../src/periphery/PositionManager.sol";
import {IPoolManager} from "../src/interfaces/IPoolManager.sol";
import {PoolKey} from "../src/interfaces/Types.sol";
import {DistributionLib} from "../src/libraries/DistributionLib.sol";
import {IPositionManager} from "../src/interfaces/IPositionManager.sol";
import {BSHLPToken} from "../src/tokens/BSHLPToken.sol";
import {IBSHLPToken} from "../src/interfaces/IBSHLPToken.sol";

// ═══════════════════ MOCK ERC20 ═══════════════════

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
        require(balanceOf[msg.sender] >= amount, "insufficient");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(allowance[from][msg.sender] >= amount, "insufficient allowance");
        require(balanceOf[from] >= amount, "insufficient");
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

// ═══════════════════ TESTS ═══════════════════

contract PositionManagerTest is Test {
    PoolManager pm;
    PositionManager mgr;

    MockToken tokenA;
    MockToken tokenB;

    PoolKey poolKey;
    bytes32 poolId;

    address user = address(0x1234);
    address governance = address(0x600D);

    uint24 constant ACTIVE_BIN = 8388608;
    uint16 constant BIN_STEP = 10;
    uint24 constant BASE_FEE = 3000;

    function setUp() public {
        pm = new PoolManager(governance);
        BSHLPToken lpToken = new BSHLPToken(address(this));
        lpToken.addMinter(address(pm));
        mgr = new PositionManager(IPoolManager(address(pm)), IBSHLPToken(address(lpToken)));

        tokenA = new MockToken("Token A", "TKA");
        tokenB = new MockToken("Token B", "TKB");
        if (address(tokenA) > address(tokenB)) {
            (tokenA, tokenB) = (tokenB, tokenA);
        }

        poolKey = PoolKey({
            tokenX: address(tokenA),
            tokenY: address(tokenB),
            binStep: BIN_STEP,
            hook: address(0)
        });

        poolId = pm.initialize(poolKey, ACTIVE_BIN, BASE_FEE);

        // Seed pool with initial liquidity (direct mint via poolManager lock)
        // Not needed for PositionManager create test if we just test position creation
    }

    function test_createPosition_spot() public {
        // Fund user
        tokenA.mint(user, 1e18);
        tokenB.mint(user, 1e18);

        vm.prank(user);
        tokenA.approve(address(mgr), type(uint256).max);
        vm.prank(user);
        tokenB.approve(address(mgr), type(uint256).max);

        vm.prank(user);
        uint256 positionId = mgr.createPosition(
            poolKey,
            DistributionLib.Strategy.Spot,
            1, // binCount (ignored for Spot)
            type(uint128).max,
            type(uint128).max,
            block.timestamp + 1 hours
        );

        IPositionManager.Position memory pos = mgr.getPosition(positionId);
        assertEq(pos.poolId, poolId);
        assertEq(pos.binIds.length, 1);
        assertEq(pos.binIds[0], ACTIVE_BIN);
        assertEq(pos.amounts.length, 1);
        assertEq(pos.amounts[0], 1e18);
        assertEq(mgr.positionOwner(positionId), user);
    }

    function test_createPosition_uniform() public {
        tokenA.mint(user, 1e18);
        tokenB.mint(user, 1e18);

        vm.prank(user);
        tokenA.approve(address(mgr), type(uint256).max);
        vm.prank(user);
        tokenB.approve(address(mgr), type(uint256).max);

        vm.prank(user);
        uint256 positionId = mgr.createPosition(
            poolKey,
            DistributionLib.Strategy.Uniform,
            5,
            type(uint128).max,
            type(uint128).max,
            block.timestamp + 1 hours
        );

        IPositionManager.Position memory pos = mgr.getPosition(positionId);
        assertEq(pos.poolId, poolId);
        assertEq(pos.binIds.length, 5);
        assertEq(pos.amounts.length, 5);
    }

    function test_createPosition_expired_reverts() public {
        vm.prank(user);
        vm.expectRevert(Expired.selector);
        mgr.createPosition(
            poolKey,
            DistributionLib.Strategy.Spot,
            1,
            type(uint128).max,
            type(uint128).max,
            block.timestamp - 1
        );
    }

    function test_getUserPositions() public {
        tokenA.mint(user, 10e18);
        tokenB.mint(user, 10e18);

        vm.prank(user);
        tokenA.approve(address(mgr), type(uint256).max);
        vm.prank(user);
        tokenB.approve(address(mgr), type(uint256).max);

        vm.startPrank(user);
        uint256 pid1 = mgr.createPosition(poolKey, DistributionLib.Strategy.Spot, 1, type(uint128).max, type(uint128).max, block.timestamp + 1 hours);
        uint256 pid2 = mgr.createPosition(poolKey, DistributionLib.Strategy.Uniform, 3, type(uint128).max, type(uint128).max, block.timestamp + 1 hours);
        vm.stopPrank();

        uint256[] memory positions = mgr.getUserPositions(user);
        assertEq(positions.length, 2);
        assertEq(positions[0], pid1);
        assertEq(positions[1], pid2);
    }

    function test_closePosition_notOwner_reverts() public {
        tokenA.mint(user, 1e18);
        tokenB.mint(user, 1e18);

        vm.prank(user);
        tokenA.approve(address(mgr), type(uint256).max);
        vm.prank(user);
        tokenB.approve(address(mgr), type(uint256).max);

        vm.prank(user);
        uint256 positionId = mgr.createPosition(
            poolKey,
            DistributionLib.Strategy.Spot,
            1,
            type(uint128).max,
            type(uint128).max,
            block.timestamp + 1 hours
        );

        address other = address(0x9999);
        vm.prank(other);
        vm.expectRevert(PositionManager.NotPositionOwner.selector);
        mgr.closePosition(positionId);
    }
}
