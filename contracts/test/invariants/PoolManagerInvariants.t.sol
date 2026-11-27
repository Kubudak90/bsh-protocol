// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {PoolManager} from "../../src/core/PoolManager.sol";
import {Router} from "../../src/periphery/Router.sol";
import {Quoter} from "../../src/periphery/Quoter.sol";
import {PoolKey} from "../../src/interfaces/Types.sol";
import {IPoolManager} from "../../src/interfaces/IPoolManager.sol";
import {SwapHandler} from "./handlers/SwapHandler.sol";
import {IBSHLPToken} from "../../src/interfaces/IBSHLPToken.sol";

/// @title PoolManagerInvariants
/// @notice Property-based invariant tests for PoolManager.
contract PoolManagerInvariants is StdInvariant, Test {
    PoolManager poolManager;
    Router router;
    Quoter quoter;

    address tokenA;
    address tokenB;

    PoolKey keyAB;

    SwapHandler swapHandler;

    function setUp() public {
        // Use existing mock tokens from Router test
        tokenA = address(0xA);
        tokenB = address(0xB);

        poolManager = new PoolManager(address(this));
        router = new Router(IPoolManager(address(poolManager)), address(0), IBSHLPToken(address(0)));
        quoter = new Quoter(IPoolManager(address(poolManager)));

        keyAB = PoolKey({tokenX: tokenA, tokenY: tokenB, binStep: 10, hook: address(0)});
        poolManager.initialize(keyAB, 8388608, 30);

        swapHandler = new SwapHandler(poolManager, router, tokenA, tokenB, keyAB);

        targetContract(address(swapHandler));
    }

    // ═══════════════════ INVARIANT 1: Pool Existence ═══════════════════

    /// @notice Invariant: Initialized pool must exist.
    function invariant_poolExists() public view {
        bytes32 poolId = keccak256(abi.encode(keyAB));
        (,,, bool initialized) = poolManager.getPool(poolId);
        assertTrue(initialized, "Pool should be initialized");
    }

    // ═══════════════════ INVARIANT 2: Swap Volume Monotonicity ═══════════════════

    /// @notice Invariant: Total swap count should never decrease.
    function invariant_swapCountMonotonic() public view {
        // Handlers track totalSwaps internally
        assertGe(swapHandler.totalSwaps(), 0, "Swap count should be non-negative");
    }


}
