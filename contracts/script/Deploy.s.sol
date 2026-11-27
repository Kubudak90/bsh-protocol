// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import {PoolManager} from "../src/core/PoolManager.sol";
import {Router} from "../src/periphery/Router.sol";
import {Quoter} from "../src/periphery/Quoter.sol";
import {IPoolManager} from "../src/interfaces/IPoolManager.sol";
import {MockERC20} from "../src/test/MockERC20.sol";
import {BSHLPToken} from "../src/tokens/BSHLPToken.sol";
import {IBSHLPToken} from "../src/interfaces/IBSHLPToken.sol";

/// @title Deploy
/// @notice Deploys BSH Protocol core contracts to Base Sepolia.
contract Deploy is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("Deployer:", deployer);
        console.log("Balance:", deployer.balance);

        vm.startBroadcast(deployerPrivateKey);

        // 1. Deploy test tokens
        MockERC20 weth = new MockERC20("Wrapped Ether", "WETH", 18);
        console.log("WETH deployed at:", address(weth));

        MockERC20 usdc = new MockERC20("USD Coin", "USDC", 6);
        console.log("USDC deployed at:", address(usdc));

        MockERC20 bsh = new MockERC20("BSH Token", "BSH", 18);
        console.log("BSH deployed at:", address(bsh));

        // 2. Deploy PoolManager (deployer = governance)
        PoolManager poolManager = new PoolManager(deployer);
        console.log("PoolManager deployed at:", address(poolManager));

        // 3. Deploy BSHLPToken
        BSHLPToken lpToken = new BSHLPToken(deployer);
        console.log("BSHLPToken deployed at:", address(lpToken));

        // 4. Deploy Router
        Router router = new Router(IPoolManager(address(poolManager)), address(0), IBSHLPToken(address(lpToken)));
        console.log("Router deployed at:", address(router));

        // 4b. Set LP token on PoolManager
        poolManager.setLPToken(IBSHLPToken(address(lpToken)));
        lpToken.addMinter(address(poolManager));

        // 5. Deploy Quoter
        Quoter quoter = new Quoter(IPoolManager(address(poolManager)));
        console.log("Quoter deployed at:", address(quoter));

        vm.stopBroadcast();

        // Log summary for next scripts
        console.log("--- DEPLOYMENT SUMMARY ---");
        console.log("WETH:", address(weth));
        console.log("USDC:", address(usdc));
        console.log("BSH:", address(bsh));
        console.log("PoolManager:", address(poolManager));
        console.log("Router:", address(router));
        console.log("Quoter:", address(quoter));
    }
}
