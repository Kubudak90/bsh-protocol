// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {PoolManager} from "../../../src/core/PoolManager.sol";
import {Router} from "../../../src/periphery/Router.sol";
import {PoolKey} from "../../../src/interfaces/Types.sol";

/// @title SwapHandler
/// @notice Handler for fuzzing swap operations in invariant tests.
contract SwapHandler is Test {
    PoolManager poolManager;
    Router router;
    address tokenA;
    address tokenB;
    PoolKey key;

    uint256 public totalSwaps;
    uint256 public totalVolume;

    constructor(PoolManager _pm, Router _router, address _a, address _b, PoolKey memory _key) {
        poolManager = _pm;
        router = _router;
        tokenA = _a;
        tokenB = _b;
        key = _key;
    }

    function swap(bool swapForY, uint128 amountIn) external {
        amountIn = uint128(bound(amountIn, 1, 1_000_000e18));

        PoolKey[] memory path = new PoolKey[](1);
        path[0] = key;
        bool[] memory swapForYArr = new bool[](1);
        swapForYArr[0] = swapForY;

        try router.swap(
            Router.SwapParams({
                path: path,
                swapForY: swapForYArr,
                amountIn: amountIn,
                minAmountOut: 0,
                deadline: block.timestamp + 300,
                hookData: ""
            })
        ) {
            totalSwaps++;
            totalVolume += amountIn;
        } catch {
            // Swaps may revert for valid reasons
        }
    }
}
