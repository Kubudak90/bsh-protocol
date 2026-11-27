// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import {PoolManager} from "../src/core/PoolManager.sol";
import {Router} from "../src/periphery/Router.sol";
import {Quoter} from "../src/periphery/Quoter.sol";
import {BSHLPToken} from "../src/tokens/BSHLPToken.sol";
import {PositionManager} from "../src/periphery/PositionManager.sol";
import {HookRegistry} from "../src/hooks/HookRegistry.sol";
import {IPoolManager} from "../src/interfaces/IPoolManager.sol";
import {IHookRegistry} from "../src/interfaces/IHookRegistry.sol";
import {IBSHLPToken} from "../src/interfaces/IBSHLPToken.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";

/// @title DeploySepolia
/// @notice Deploys BSH Protocol to Sepolia testnet.
/// @dev Run with:
///      forge script script/DeploySepolia.s.sol --rpc-url $SEPOLIA_RPC --broadcast --verify
contract DeploySepolia is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        address weth = vm.envOr("WETH_ADDRESS", address(0));

        console.log("Deployer:", deployer);

        vm.startBroadcast(deployerPrivateKey);

        // 1. Deploy HookRegistry
        HookRegistry hookRegistry = new HookRegistry(deployer);
        console.log("HookRegistry:", address(hookRegistry));

        // 2. Deploy PoolManager (deployer = governance initially)
        PoolManager poolManager = new PoolManager(deployer);
        console.log("PoolManager:", address(poolManager));

        // 3. Set HookRegistry on PoolManager
        poolManager.setHookRegistry(IHookRegistry(address(hookRegistry)));
        console.log("HookRegistry linked to PoolManager");

        // 3b. Set LP token on PoolManager (will be done after LP token deployment, see step 8b)

        // 4. Deploy BSHLPToken
        BSHLPToken lpToken = new BSHLPToken(deployer);
        console.log("BSHLPToken:", address(lpToken));

        // 5. Deploy Router (with WETH if available)
        Router router = new Router(IPoolManager(address(poolManager)), weth, IBSHLPToken(address(lpToken)));
        console.log("Router:", address(router));

        // 6. Deploy Quoter
        Quoter quoter = new Quoter(IPoolManager(address(poolManager)));
        console.log("Quoter:", address(quoter));

        // 7. Deploy PositionManager
        PositionManager positionManager = new PositionManager(IPoolManager(address(poolManager)), IBSHLPToken(address(lpToken)));
        console.log("PositionManager:", address(positionManager));

        // 8. Authorize minters on LP token
        lpToken.addMinter(address(poolManager));
        lpToken.addMinter(address(positionManager));
        console.log("Minters authorized");

        // 8b. Link LP token to PoolManager
        poolManager.setLPToken(IBSHLPToken(address(lpToken)));
        console.log("LP token linked to PoolManager");

        vm.stopBroadcast();

        console.log("--- SEPOLIA DEPLOYMENT COMPLETE ---");
        console.log("HookRegistry:", address(hookRegistry));
        console.log("PoolManager:", address(poolManager));
        console.log("BSHLPToken:", address(lpToken));
        console.log("Router:", address(router));
        console.log("Quoter:", address(quoter));
        console.log("PositionManager:", address(positionManager));
    }
}
