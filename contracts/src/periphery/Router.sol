// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPoolManager} from "../interfaces/IPoolManager.sol";
import {ILockCallback} from "../interfaces/ILockCallback.sol";
import {PoolKey} from "../interfaces/Types.sol";
import {
    Expired,
    EmptyPath,
    PathMismatch,
    ZeroAmount,
    InsufficientOutput,
    EmptyBins,
    ExcessiveX,
    ExcessiveY,
    InsufficientX,
    InsufficientY,
    InvalidOp,
    TransferFromFailed,
    TransferFailed
} from "../interfaces/Errors.sol";
import {IWETH} from "../interfaces/IWETH.sol";
import {IBSHLPToken} from "../interfaces/IBSHLPToken.sol";
import {SafeERC20} from "../libraries/SafeERC20.sol";

/// @title Router
/// @notice User-facing periphery contract that abstracts the PoolManager lock mechanism.
/// @dev Users interact with this contract to swap, add liquidity, and remove liquidity.
///      The Router acquires a lock on the PoolManager, performs operations inside the
///      callback, and handles settlement (token transfers in/out).
contract Router is ILockCallback {
    // ═══════════════════ STATE ═══════════════════

    /// @notice The PoolManager singleton.
    IPoolManager public immutable poolManager;

    /// @notice The WETH contract for ETH wrapping/unwrapping.
    IWETH public immutable weth;

    /// @notice The ERC-1155 LP token contract.
    IBSHLPToken public immutable lpToken;

    // ═══════════════════ OPERATION TYPES ═══════════════════

    uint8 constant OP_SWAP = 1;
    uint8 constant OP_MINT = 2;
    uint8 constant OP_BURN = 3;

    // ═══════════════════ STRUCTS ═══════════════════

    /// @notice Parameters for a swap operation.
    struct SwapParams {
        PoolKey[] path;       // Array of pool keys for multi-hop
        bool[] swapForY;      // Direction for each hop
        uint128 amountIn;     // Total input amount
        uint128 minAmountOut; // Minimum acceptable output (slippage protection)
        uint256 deadline;     // Transaction deadline timestamp
        bytes hookData;       // Data forwarded to hooks
    }

    /// @notice Parameters for adding liquidity.
    struct MintParams {
        PoolKey key;
        uint24[] binIds;
        uint256[] amounts;
        uint128 maxAmountX;    // Maximum X token to spend
        uint128 maxAmountY;    // Maximum Y token to spend
        uint256 deadline;
        bytes hookData;
    }

    /// @notice Parameters for removing liquidity.
    struct BurnParams {
        PoolKey key;
        uint24[] binIds;
        uint256[] amounts;
        uint128 minAmountX;    // Minimum X token to receive
        uint128 minAmountY;    // Minimum Y token to receive
        uint256 deadline;
        bytes hookData;
    }

    // ═══════════════════ EVENTS ═══════════════════

    event SwapExecuted(
        address indexed sender,
        uint128 amountIn,
        uint128 amountOut
    );

    event LiquidityAdded(
        address indexed sender,
        bytes32 indexed poolId,
        uint128 amountX,
        uint128 amountY
    );

    event LiquidityRemoved(
        address indexed sender,
        bytes32 indexed poolId,
        uint128 amountX,
        uint128 amountY
    );

    // ═══════════════════ MODIFIERS ═══════════════════

    modifier checkDeadline(uint256 deadline) {
        if (block.timestamp > deadline) revert Expired();
        _;
    }

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    constructor(IPoolManager _poolManager, address _weth, IBSHLPToken _lpToken) {
        poolManager = _poolManager;
        weth = IWETH(_weth);
        lpToken = _lpToken;
    }

    // ═══════════════════ EXTERNAL ENTRY POINTS ═══════════════════

    /// @notice Execute a swap (single or multi-hop).
    /// @param params The swap parameters.
    /// @return amountOut The actual output amount received.
    function swap(SwapParams calldata params)
        external
        payable
        checkDeadline(params.deadline)
        returns (uint128 amountOut)
    {
        if (params.path.length == 0) revert EmptyPath();
        if (params.path.length != params.swapForY.length) revert PathMismatch();
        if (params.amountIn == 0) revert ZeroAmount();

        bytes memory result = poolManager.lock(
            abi.encode(OP_SWAP, msg.sender, abi.encode(params))
        );
        amountOut = abi.decode(result, (uint128));

        if (amountOut < params.minAmountOut) revert InsufficientOutput();
        emit SwapExecuted(msg.sender, params.amountIn, amountOut);
    }

    /// @notice Add liquidity to specific bins.
    /// @param params The mint parameters.
    /// @return amountX Actual X tokens deposited.
    /// @return amountY Actual Y tokens deposited.
    function addLiquidity(MintParams calldata params)
        external
        checkDeadline(params.deadline)
        returns (uint128 amountX, uint128 amountY)
    {
        if (params.binIds.length == 0) revert EmptyBins();

        bytes memory result = poolManager.lock(
            abi.encode(OP_MINT, msg.sender, abi.encode(params))
        );
        (amountX, amountY) = abi.decode(result, (uint128, uint128));

        if (amountX > params.maxAmountX) revert ExcessiveX();
        if (amountY > params.maxAmountY) revert ExcessiveY();

        emit LiquidityAdded(msg.sender, _poolId(params.key), amountX, amountY);
    }

    /// @notice Remove liquidity from specific bins.
    /// @param params The burn parameters.
    /// @return amountX Actual X tokens received.
    /// @return amountY Actual Y tokens received.
    function removeLiquidity(BurnParams calldata params)
        external
        checkDeadline(params.deadline)
        returns (uint128 amountX, uint128 amountY)
    {
        if (params.binIds.length == 0) revert EmptyBins();

        bytes memory result = poolManager.lock(
            abi.encode(OP_BURN, msg.sender, abi.encode(params))
        );
        (amountX, amountY) = abi.decode(result, (uint128, uint128));

        if (amountX < params.minAmountX) revert InsufficientX();
        if (amountY < params.minAmountY) revert InsufficientY();

        emit LiquidityRemoved(msg.sender, _poolId(params.key), amountX, amountY);
    }

    // ═══════════════════ LOCK CALLBACK ═══════════════════

    /// @inheritdoc ILockCallback
    /// @dev Called by PoolManager during lock(). Routes to the appropriate operation.
    function lockCallback(bytes calldata data) external override returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert InvalidOp();

        (uint8 op, address sender, bytes memory opData) = abi.decode(data, (uint8, address, bytes));

        if (op == OP_SWAP) {
            return _executeSwap(sender, opData);
        } else if (op == OP_MINT) {
            return _executeMint(sender, opData);
        } else if (op == OP_BURN) {
            return _executeBurn(sender, opData);
        } else {
            revert InvalidOp();
        }
    }

    // ═══════════════════ INTERNAL: Swap Execution ═══════════════════

    /// @dev Execute a swap inside the lock callback.
    function _executeSwap(address sender, bytes memory data) internal returns (bytes memory) {
        SwapParams memory params = abi.decode(data, (SwapParams));

        uint128 currentAmountIn = params.amountIn;
        uint128 finalAmountOut;

        // Transfer initial input tokens from sender to PoolManager
        address firstTokenIn = params.swapForY[0] ? params.path[0].tokenX : params.path[0].tokenY;

        // Execute each hop
        for (uint256 i = 0; i < params.path.length; i++) {
            (int128 deltaX, int128 deltaY) = poolManager.swap(
                params.path[i],
                params.swapForY[i],
                currentAmountIn,
                params.hookData
            );

            // Determine output amount for this hop
            uint128 hopOut;
            if (params.swapForY[i]) {
                hopOut = uint128(-deltaY); // We receive Y
            } else {
                hopOut = uint128(-deltaX); // We receive X
            }

            // If not the last hop, the output becomes the next input
            if (i < params.path.length - 1) {
                currentAmountIn = hopOut;
            } else {
                finalAmountOut = hopOut;
            }
        }

        // Settlement: pay the input token (positive delta) and take the output token (negative delta).
        // For multi-hop swaps, intermediate token deltas cancel out because the output of
        // hop N becomes the exact input of hop N+1.
        _settleWithTransferFrom(sender, firstTokenIn);

        address lastTokenOut;
        if (params.swapForY[params.path.length - 1]) {
            lastTokenOut = params.path[params.path.length - 1].tokenY;
        } else {
            lastTokenOut = params.path[params.path.length - 1].tokenX;
        }

        // If output is WETH, unwrap to ETH and send native ETH to sender
        if (lastTokenOut == address(weth)) {
            poolManager.take(lastTokenOut, address(this), finalAmountOut);
            weth.withdraw(finalAmountOut);
            (bool success, ) = sender.call{value: finalAmountOut}("");
            if (!success) revert TransferFailed();
        } else {
            poolManager.take(lastTokenOut, sender, finalAmountOut);
        }

        return abi.encode(finalAmountOut);
    }

    // ═══════════════════ INTERNAL: Mint Execution ═══════════════════

    /// @dev Execute a mint inside the lock callback.
    function _executeMint(address sender, bytes memory data) internal returns (bytes memory) {
        MintParams memory params = abi.decode(data, (MintParams));

        (int128 deltaX, int128 deltaY) = poolManager.mint(
            params.key,
            params.binIds,
            params.amounts,
            params.hookData
        );

        // Transfer LP tokens from Router to user
        bytes32 poolId = _poolId(params.key);
        for (uint256 i = 0; i < params.binIds.length; i++) {
            uint256 tokenId = lpToken.getTokenId(poolId, params.binIds[i]);
            uint256 balance = lpToken.balanceOf(address(this), tokenId);
            if (balance > 0) {
                lpToken.safeTransferFrom(address(this), sender, tokenId, balance, "");
            }
        }

        // Settle: transfer tokens from user to pool manager
        uint128 amountX = deltaX > 0 ? uint128(deltaX) : 0;
        uint128 amountY = deltaY > 0 ? uint128(deltaY) : 0;

        if (amountX > 0) {
            _settleWithTransferFrom(sender, params.key.tokenX);
        }
        if (amountY > 0) {
            _settleWithTransferFrom(sender, params.key.tokenY);
        }

        return abi.encode(amountX, amountY);
    }

    // ═══════════════════ INTERNAL: Burn Execution ═══════════════════

    /// @dev Execute a burn inside the lock callback.
    function _executeBurn(address sender, bytes memory data) internal returns (bytes memory) {
        BurnParams memory params = abi.decode(data, (BurnParams));

        // Pull LP tokens from user to Router before burning
        bytes32 poolId = _poolId(params.key);
        for (uint256 i = 0; i < params.binIds.length; i++) {
            uint256 tokenId = lpToken.getTokenId(poolId, params.binIds[i]);
            lpToken.safeTransferFrom(sender, address(this), tokenId, params.amounts[i], "");
        }

        (int128 deltaX, int128 deltaY) = poolManager.burn(
            params.key,
            params.binIds,
            params.amounts,
            params.hookData
        );

        // Take: transfer tokens from pool manager to user
        uint128 amountX = deltaX < 0 ? uint128(-deltaX) : 0;
        uint128 amountY = deltaY < 0 ? uint128(-deltaY) : 0;

        if (amountX > 0) {
            poolManager.take(params.key.tokenX, sender, amountX);
        }
        if (amountY > 0) {
            poolManager.take(params.key.tokenY, sender, amountY);
        }

        return abi.encode(amountX, amountY);
    }

    // ═══════════════════ INTERNAL: Settlement Helpers ═══════════════════

    /// @dev Transfer tokens from sender to PoolManager, then call settle.
    function _settleWithTransferFrom(address sender, address token) internal {
        uint256 amount = poolManager.settle(token);
        if (amount > 0) {
            // If token is WETH and Router holds ETH, wrap it before transferring
            if (token == address(weth) && address(this).balance >= amount) {
                weth.deposit{value: amount}();
                SafeERC20.safeTransfer(token, address(poolManager), amount);
            } else {
                _transferFrom(sender, address(poolManager), token, amount);
            }
        }
    }

    /// @dev Try to settle a token if there is a positive delta. No-op if no delta.
    function _trySettle(address sender, address token) internal {
        // Try settle - will revert if no positive delta, so we use try/catch
        try poolManager.settle(token) returns (uint256 amount) {
            if (amount > 0) {
                _transferFrom(sender, address(poolManager), token, amount);
            }
        } catch {}
    }

    /// @dev Transfer ERC-20 tokens from one address to another.
    function _transferFrom(address from, address to, address token, uint256 amount) internal {
        SafeERC20.safeTransferFrom(token, from, to, amount);
    }

    // ═══════════════════ INTERNAL: Helpers ═══════════════════

    function _poolId(PoolKey memory key) internal pure returns (bytes32) {
        return keccak256(abi.encode(key));
    }

    /// @notice Accept ETH from WETH contract only.
    receive() external payable {
        if (msg.sender != address(weth)) revert TransferFailed();
    }
}
