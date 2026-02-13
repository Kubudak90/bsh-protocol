// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import {IPoolManager} from "../src/interfaces/IPoolManager.sol";
import {PoolKey} from "../src/interfaces/Types.sol";
import {Router} from "../src/periphery/Router.sol";
import {Quoter} from "../src/periphery/Quoter.sol";
import {MockERC20} from "../src/test/MockERC20.sol";

/// @title TestSwaps
/// @notice Runs swap test scenarios on Base Sepolia after pool setup.
/// @dev Token ordering on Base Sepolia:
///      USDC (0xab79) < WETH (0xBEf8) → WETH/USDC pool: tokenX=USDC, tokenY=WETH
///      BSH  (0x4610) < USDC (0xab79) → BSH/USDC pool:  tokenX=BSH,  tokenY=USDC
///      BSH  (0x4610) < WETH (0xBEf8) → BSH/WETH pool:  tokenX=BSH,  tokenY=WETH
contract TestSwaps is Script {
    uint24 constant OFFSET = 8_388_608;

    // Storage variables to avoid stack-too-deep
    Router router;
    Quoter quoter;
    IPoolManager pm;
    address deployer;

    address wethAddr;
    address usdcAddr;
    address bshAddr;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        deployer = vm.addr(pk);

        wethAddr = vm.envAddress("WETH");
        usdcAddr = vm.envAddress("USDC");
        bshAddr  = vm.envAddress("BSH");
        pm = IPoolManager(vm.envAddress("POOL_MANAGER"));
        router = Router(payable(vm.envAddress("ROUTER")));
        quoter = Quoter(vm.envAddress("QUOTER"));

        vm.startBroadcast(pk);

        // Mint & approve for testing
        _mintAndApprove();

        // Run test scenarios
        _test1_simpleSwapXtoY();
        _test2_simpleSwapYtoX();
        _test3_largeSwapMultiBin();
        _test4_multiHop();
        _test5_quoterAccuracy();

        vm.stopBroadcast();

        console.log("--- FINAL BALANCES ---");
        console.log("WETH:", MockERC20(wethAddr).balanceOf(deployer));
        console.log("USDC:", MockERC20(usdcAddr).balanceOf(deployer));
        console.log("BSH:", MockERC20(bshAddr).balanceOf(deployer));
    }

    function _mintAndApprove() internal {
        address r = address(router);
        // Mint appropriate amounts per token decimals
        MockERC20(wethAddr).mint(deployer, 1_000_000 * 1e18);
        MockERC20(usdcAddr).mint(deployer, 1_000_000 * 1e6);
        MockERC20(bshAddr).mint(deployer, 1_000_000 * 1e18);
        MockERC20(wethAddr).approve(r, type(uint256).max);
        MockERC20(usdcAddr).approve(r, type(uint256).max);
        MockERC20(bshAddr).approve(r, type(uint256).max);
    }

    /// @dev Test 1: Small swap X→Y on WETH/USDC pool
    ///      tokenX=USDC, tokenY=WETH. Selling USDC for WETH.
    ///      Active bin reserve: ~5e10 each side. Swap 1e9 (small, intra-bin).
    function _test1_simpleSwapXtoY() internal {
        console.log("=== TEST 1: USDC->WETH swap (1e9 USDC, intra-bin) ===");
        PoolKey memory key = _sortedKey(wethAddr, usdcAddr, 10, address(0));

        uint128 out = _doSwap(key, true, 1e9);
        console.log("  amountIn (USDC):", uint256(1e9));
        console.log("  amountOut (WETH):", uint256(out));
        _logPoolState(key, "WETH/USDC");
    }

    /// @dev Test 2: Reverse swap Y→X on WETH/USDC pool
    ///      Selling WETH for USDC.
    function _test2_simpleSwapYtoX() internal {
        console.log("=== TEST 2: WETH->USDC swap (1e9 WETH, reverse) ===");
        PoolKey memory key = _sortedKey(wethAddr, usdcAddr, 10, address(0));

        uint128 out = _doSwap(key, false, 1e9);
        console.log("  amountIn (WETH):", uint256(1e9));
        console.log("  amountOut (USDC):", uint256(out));
        _logPoolState(key, "WETH/USDC");
    }

    /// @dev Test 3: Large swap crossing multiple bins on BSH/WETH pool
    ///      tokenX=BSH, tokenY=WETH. Both 18 dec. Active bin: ~5e22 each.
    ///      Swap 2e23 BSH (should cross ~4 bins).
    function _test3_largeSwapMultiBin() internal {
        console.log("=== TEST 3: BSH->WETH large swap (2e23, multi-bin) ===");
        PoolKey memory key = _sortedKey(bshAddr, wethAddr, 20, address(0));

        uint128 out = _doSwap(key, true, 2e23);
        console.log("  amountIn (BSH):", uint256(2e23));
        console.log("  amountOut (WETH):", uint256(out));
        _logPoolState(key, "BSH/WETH");
    }

    /// @dev Test 4: Multi-hop BSH → WETH → USDC (2-hop swap)
    function _test4_multiHop() internal {
        console.log("=== TEST 4: Multi-hop BSH -> WETH -> USDC ===");

        PoolKey[] memory path = new PoolKey[](2);
        bool[] memory dirs = new bool[](2);

        // Hop 1: BSH -> WETH (BSH=tokenX, WETH=tokenY → swapForY=true)
        path[0] = _sortedKey(bshAddr, wethAddr, 20, address(0));
        dirs[0] = true; // BSH is tokenX (0x4610 < 0xBEf8), sell X for Y

        // Hop 2: WETH -> USDC (USDC=tokenX, WETH=tokenY → swapForY=false to sell WETH)
        path[1] = _sortedKey(wethAddr, usdcAddr, 10, address(0));
        dirs[1] = false; // WETH is tokenY, sell Y for X (get USDC)

        uint128 amountIn = 1e8; // Must be small — WETH/USDC pool has tiny reserves (~5e10)
        uint128 out = router.swap(Router.SwapParams({
            path: path,
            swapForY: dirs,
            amountIn: amountIn,
            minAmountOut: 0,
            deadline: block.timestamp + 300,
            hookData: ""
        }));

        console.log("  amountIn (BSH):", uint256(amountIn));
        console.log("  amountOut (USDC):", uint256(out));
    }

    /// @dev Test 5: Compare Quoter estimate vs actual swap on BSH/WETH pool
    function _test5_quoterAccuracy() internal {
        console.log("=== TEST 5: Quoter accuracy check (BSH/WETH) ===");
        PoolKey memory key = _sortedKey(bshAddr, wethAddr, 20, address(0));
        uint128 amountIn = 1e21;

        (uint128 quotedOut, uint24 binsCrossed, uint128 totalFee) =
            quoter.quoteSwap(key, true, amountIn);
        console.log("  Quoted out:", uint256(quotedOut));
        console.log("  Bins crossed:", uint256(binsCrossed));
        console.log("  Total fee:", uint256(totalFee));

        uint128 actualOut = _doSwap(key, true, amountIn);
        console.log("  Actual out:", uint256(actualOut));
        console.log("  Match:", actualOut >= quotedOut ? "OK" : "SLIPPAGE");
    }

    // ═══════════════════ HELPERS ═══════════════════

    function _doSwap(PoolKey memory key, bool swapForY, uint128 amountIn) internal returns (uint128) {
        PoolKey[] memory path = new PoolKey[](1);
        path[0] = key;
        bool[] memory dirs = new bool[](1);
        dirs[0] = swapForY;

        return router.swap(Router.SwapParams({
            path: path,
            swapForY: dirs,
            amountIn: amountIn,
            minAmountOut: 0,
            deadline: block.timestamp + 300,
            hookData: ""
        }));
    }

    function _logPoolState(PoolKey memory key, string memory label) internal view {
        bytes32 poolId = keccak256(abi.encode(key));
        (uint24 activeBinId, , , ) = pm.getPool(poolId);
        console.log("  Pool", label, "activeBin:", uint256(activeBinId));
    }

    function _sortedKey(
        address tokenA,
        address tokenB,
        uint16 binStep,
        address hook
    ) internal pure returns (PoolKey memory) {
        if (tokenA < tokenB) {
            return PoolKey(tokenA, tokenB, binStep, hook);
        } else {
            return PoolKey(tokenB, tokenA, binStep, hook);
        }
    }
}
