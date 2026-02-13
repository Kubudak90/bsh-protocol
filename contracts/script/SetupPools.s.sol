// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import {IPoolManager} from "../src/interfaces/IPoolManager.sol";
import {PoolKey} from "../src/interfaces/Types.sol";
import {Router} from "../src/periphery/Router.sol";
import {MockERC20} from "../src/test/MockERC20.sol";

/// @title SetupPools
/// @notice Initializes pools and seeds liquidity on Base Sepolia.
/// @dev Run AFTER Deploy.s.sol. Reads deployed addresses from env vars.
contract SetupPools is Script {
    uint24 constant OFFSET = 8_388_608; // 2^23, price = 1.0 at this bin

    // Stored in storage to reduce stack depth
    IPoolManager pm;
    Router router;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);

        pm = IPoolManager(vm.envAddress("POOL_MANAGER"));
        router = Router(payable(vm.envAddress("ROUTER")));

        vm.startBroadcast(pk);

        // Mint & approve tokens
        _mintAndApprove(deployer);

        // Initialize pools & add liquidity
        // LP amounts must be scaled to the smaller-decimal token in the pair
        _setupPool(
            vm.envAddress("WETH"), vm.envAddress("USDC"),
            10, 30, 100_000 * 1e6, "WETH/USDC"  // USDC is 6 dec
        );
        _setupPool(
            vm.envAddress("BSH"), vm.envAddress("WETH"),
            20, 50, 100_000 * 1e18, "BSH/WETH"  // both 18 dec
        );
        _setupPool(
            vm.envAddress("BSH"), vm.envAddress("USDC"),
            15, 30, 100_000 * 1e6, "BSH/USDC"   // USDC is 6 dec
        );

        vm.stopBroadcast();
        console.log("--- SETUP COMPLETE ---");
    }

    function _mintAndApprove(address deployer) internal {
        address routerAddr = address(router);

        MockERC20 weth = MockERC20(vm.envAddress("WETH"));
        weth.mint(deployer, 10_000_000 * 1e18);
        weth.approve(routerAddr, type(uint256).max);

        MockERC20 usdc = MockERC20(vm.envAddress("USDC"));
        usdc.mint(deployer, 10_000_000 * 1e6);
        usdc.approve(routerAddr, type(uint256).max);

        MockERC20 bshToken = MockERC20(vm.envAddress("BSH"));
        bshToken.mint(deployer, 10_000_000 * 1e18);
        bshToken.approve(routerAddr, type(uint256).max);

        console.log("Minted 10M tokens each & approved Router");
    }

    function _setupPool(
        address tokenA,
        address tokenB,
        uint16 binStep,
        uint24 baseFee,
        uint256 amountPerBin,
        string memory label
    ) internal {
        PoolKey memory key = _sortedKey(tokenA, tokenB, binStep, address(0));

        bytes32 poolId = pm.initialize(key, OFFSET, baseFee);
        console.log(string.concat("Pool ", label, " initialized"));
        console.logBytes32(poolId);

        // Add liquidity: ±5 bins around OFFSET
        uint24[] memory binIds = new uint24[](11);
        uint256[] memory amounts = new uint256[](11);
        for (uint256 i = 0; i < 11; i++) {
            binIds[i] = uint24(OFFSET - 5 + i);
            amounts[i] = amountPerBin;
        }

        router.addLiquidity(
            Router.MintParams({
                key: key,
                binIds: binIds,
                amounts: amounts,
                maxAmountX: type(uint128).max,
                maxAmountY: type(uint128).max,
                deadline: block.timestamp + 300,
                hookData: ""
            })
        );
        console.log(string.concat("Liquidity added to ", label));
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
