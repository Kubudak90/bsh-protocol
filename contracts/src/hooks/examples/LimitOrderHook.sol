// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BaseHook} from "../BaseHook.sol";
import {IHook} from "../../interfaces/IHook.sol";
import {IPoolManager} from "../../interfaces/IPoolManager.sol";
import {PoolKey} from "../../interfaces/Types.sol";
import {PoolKeyLib} from "../../libraries/PoolKeyLib.sol";
import {BinMath} from "../../libraries/BinMath.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";

/// @title LimitOrderHook
/// @notice On-chain limit order system for BSH Protocol pools.
/// @dev Tier 0 hook that uses the `onBinCross` callback to detect when price
///      crosses a target bin and automatically fills matching limit orders.
///
///      Users place orders by depositing tokens at a target bin. When the
///      pool's active bin crosses that target, the order is marked as filled
///      and the user can claim the output tokens.
///
///      **Gas note (production):** Iterating over all orders at a bin inside
///      `onBinCross` can be gas-expensive if many orders accumulate. A production
///      deployment should cap the iteration count or use an off-chain keeper pattern
///      to batch-fill orders after a bin cross event.
contract LimitOrderHook is BaseHook {
    using PoolKeyLib for PoolKey;

    // ═══════════════════ DATA STRUCTURES ═══════════════════

    /// @notice Represents a single limit order.
    /// @param owner The address that placed the order.
    /// @param amountIn Amount of input tokens deposited.
    /// @param amountFilled Amount of output tokens received upon fill.
    /// @param swapForY Direction: true = selling tokenX for tokenY, false = selling tokenY for tokenX.
    /// @param filled Whether the order has been filled by a bin cross.
    /// @param claimed Whether the user has claimed the output (or cancelled).
    struct LimitOrder {
        address owner;
        uint128 amountIn;
        uint128 amountFilled;
        bool swapForY;
        bool filled;
        bool claimed;
    }

    // ═══════════════════ STATE ═══════════════════

    /// @notice Next order ID counter.
    uint256 public nextOrderId;

    /// @notice Maximum orders to fill per bin cross to prevent gas exhaustion.
    uint256 constant MAX_ORDERS_PER_CROSS = 50;

    /// @notice All orders indexed by their ID.
    mapping(uint256 orderId => LimitOrder) public orders;

    /// @notice Orders placed at each bin for each pool.
    /// @dev poolId => binId => array of order IDs.
    mapping(bytes32 => mapping(uint24 => uint256[])) public binOrders;

    /// @notice Stored pool keys for pools that have active orders.
    mapping(bytes32 poolId => PoolKey) public poolKeys;

    // ═══════════════════ EVENTS ═══════════════════

    /// @notice Emitted when a new limit order is placed.
    event OrderPlaced(
        uint256 indexed orderId,
        bytes32 indexed poolId,
        uint24 targetBinId,
        address owner,
        uint128 amount,
        bool swapForY
    );

    /// @notice Emitted when a limit order is filled during a bin cross.
    event OrderFilled(uint256 indexed orderId, uint128 amountFilled);

    /// @notice Emitted when a user claims the output of a filled order.
    event OrderClaimed(uint256 indexed orderId, address owner, uint128 amount);

    /// @notice Emitted when a user cancels an unfilled order and receives a refund.
    event OrderCancelled(uint256 indexed orderId, address owner, uint128 refund);

    /// @notice Emitted when some orders at a bin could not be filled due to gas limit.
    event OrdersSkipped(bytes32 indexed poolId, uint24 indexed binId, uint256 skippedCount);

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    /// @param _poolManager The BSH Protocol PoolManager singleton.
    constructor(IPoolManager _poolManager) BaseHook(_poolManager) {}

    // ═══════════════════ USER FUNCTIONS ═══════════════════

    /// @notice Place a limit order at a target bin.
    /// @dev Transfers the input tokens from the caller to this contract.
    ///      The target bin must be on the correct side of the current active bin:
    ///      - swapForY (selling X): target must be ABOVE active bin (price goes up).
    ///      - !swapForY (selling Y): target must be BELOW active bin (price goes down).
    /// @param key The pool key identifying the pool.
    /// @param targetBinId The bin ID where the order should execute.
    /// @param amountIn Amount of input tokens to sell.
    /// @param swapForY true = sell tokenX for tokenY, false = sell tokenY for tokenX.
    /// @return orderId The unique identifier for the newly created order.
    function placeOrder(
        PoolKey calldata key,
        uint24 targetBinId,
        uint128 amountIn,
        bool swapForY
    ) external returns (uint256 orderId) {
        require(amountIn > 0, "LimitOrder: ZERO_AMOUNT");

        bytes32 poolId = key.toId();

        // Store pool key for later use in fill calculations
        if (poolKeys[poolId].binStep == 0) {
            poolKeys[poolId] = key;
        }

        // Verify the target bin is on the correct side of the current price.
        // swapForY (selling X): expect price to go UP, so target > active.
        // !swapForY (selling Y): expect price to go DOWN, so target < active.
        (uint24 activeBinId,,,) = poolManager.getPool(poolId);
        if (swapForY) {
            require(targetBinId > activeBinId, "LimitOrder: TARGET_BELOW_PRICE");
        } else {
            require(targetBinId < activeBinId, "LimitOrder: TARGET_ABOVE_PRICE");
        }

        // Transfer input tokens from user to this contract
        address tokenIn = swapForY ? key.tokenX : key.tokenY;
        IERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn);

        // Create the order
        orderId = nextOrderId++;
        orders[orderId] = LimitOrder({
            owner: msg.sender,
            amountIn: amountIn,
            amountFilled: 0,
            swapForY: swapForY,
            filled: false,
            claimed: false
        });

        binOrders[poolId][targetBinId].push(orderId);

        emit OrderPlaced(orderId, poolId, targetBinId, msg.sender, amountIn, swapForY);
    }

    /// @notice Claim the output tokens from a filled limit order.
    /// @dev Reverts if the order is not filled, already claimed, or the caller is not the owner.
    /// @param orderId The ID of the order to claim.
    /// @param key The pool key (needed to determine the output token).
    function claimOrder(uint256 orderId, PoolKey calldata key) external {
        LimitOrder storage order = orders[orderId];
        require(order.owner == msg.sender, "LimitOrder: NOT_OWNER");
        require(order.filled, "LimitOrder: NOT_FILLED");
        require(!order.claimed, "LimitOrder: ALREADY_CLAIMED");

        order.claimed = true;

        // If swapForY, user sold X and receives Y. Otherwise, sold Y and receives X.
        address tokenOut = order.swapForY ? key.tokenY : key.tokenX;
        IERC20(tokenOut).transfer(msg.sender, order.amountFilled);

        emit OrderClaimed(orderId, msg.sender, order.amountFilled);
    }

    /// @notice Cancel an unfilled limit order and receive a full refund.
    /// @dev Reverts if the order is already filled, already claimed/cancelled, or the caller is not the owner.
    /// @param orderId The ID of the order to cancel.
    /// @param key The pool key (needed to determine the refund token).
    function cancelOrder(uint256 orderId, PoolKey calldata key) external {
        LimitOrder storage order = orders[orderId];
        require(order.owner == msg.sender, "LimitOrder: NOT_OWNER");
        require(!order.filled, "LimitOrder: ALREADY_FILLED");
        require(!order.claimed, "LimitOrder: ALREADY_CLAIMED");

        // Mark as claimed to prevent double-cancel
        order.claimed = true;

        // Refund input tokens
        address tokenIn = order.swapForY ? key.tokenX : key.tokenY;
        IERC20(tokenIn).transfer(msg.sender, order.amountIn);

        emit OrderCancelled(orderId, msg.sender, order.amountIn);
    }

    // ═══════════════════ HOOK CALLBACKS ═══════════════════

    /// @notice Called by PoolManager when the active bin changes during a swap.
    /// @dev Iterates over all orders at the newly entered bin and fills those
    ///      whose direction matches the price movement.
    ///
    ///      **Gas warning:** In production, limit the iteration count or use an
    ///      off-chain keeper to fill orders after bin cross events.
    function onBinCross(
        PoolKey calldata key,
        uint24, /* fromBinId */
        uint24 toBinId,
        bool direction
    ) external override onlyPoolManager returns (bytes4) {
        bytes32 poolId = key.toId();

        // Fill matching orders at the crossed-into bin.
        // direction=true means price moving UP (higher bins).
        // direction=false means price moving DOWN (lower bins).
        _fillOrdersAtBin(poolId, key, toBinId, direction);

        return IHook.onBinCross.selector;
    }

    // ═══════════════════ INTERNAL ═══════════════════

    /// @dev Iterate orders at a specific bin and fill those whose direction matches.
    /// @param poolId The pool identifier.
    /// @param key The pool key (needed for price calculation).
    /// @param binId The bin that was just crossed into.
    /// @param priceMovingUp true if price is moving to higher bins.
    function _fillOrdersAtBin(
        bytes32 poolId,
        PoolKey calldata key,
        uint24 binId,
        bool priceMovingUp
    ) internal {
        uint256[] storage orderIds = binOrders[poolId][binId];
        uint256 orderCount = orderIds.length;
        uint256 limit = orderCount > MAX_ORDERS_PER_CROSS ? MAX_ORDERS_PER_CROSS : orderCount;

        for (uint256 i = 0; i < limit; i++) {
            LimitOrder storage order = orders[orderIds[i]];

            // Skip already-filled or cancelled orders
            if (order.filled || order.claimed) continue;

            // swapForY orders fill when price moves UP (bin increases).
            // !swapForY orders fill when price moves DOWN (bin decreases).
            if (order.swapForY == priceMovingUp) {
                order.filled = true;

                // Calculate fill amount using the bin price.
                // getPriceFromId returns a 128.128 fixed-point price.
                uint256 price = BinMath.getPriceFromId(binId, key.binStep);

                if (order.swapForY) {
                    // Selling X for Y: amountOut = amountIn * price / SCALE
                    order.amountFilled = uint128(
                        BinMath.mulDiv(uint256(order.amountIn), price, BinMath.SCALE)
                    );
                } else {
                    // Selling Y for X: amountOut = amountIn * SCALE / price
                    order.amountFilled = uint128(
                        BinMath.mulDiv(uint256(order.amountIn), BinMath.SCALE, price)
                    );
                }

                emit OrderFilled(orderIds[i], order.amountFilled);
            }
        }

        if (orderCount > MAX_ORDERS_PER_CROSS) {
            emit OrdersSkipped(poolId, binId, orderCount - MAX_ORDERS_PER_CROSS);
        }
    }

    // ═══════════════════ VIEW FUNCTIONS ═══════════════════

    /// @notice Get the full details of a limit order.
    /// @param orderId The order ID to query.
    /// @return The LimitOrder struct.
    function getOrder(uint256 orderId) external view returns (LimitOrder memory) {
        return orders[orderId];
    }

    /// @notice Get all order IDs placed at a specific bin in a pool.
    /// @param poolId The pool identifier.
    /// @param binId The bin ID to query.
    /// @return Array of order IDs.
    function getOrdersAtBin(bytes32 poolId, uint24 binId) external view returns (uint256[] memory) {
        return binOrders[poolId][binId];
    }
}
