// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHook} from "../interfaces/IHook.sol";
import {IPoolManager} from "../interfaces/IPoolManager.sol";
import {PoolKey} from "../interfaces/Types.sol";

/// @title BaseHook
/// @notice Abstract base contract for BSH Protocol hook developers.
/// @dev Provides default no-op implementations of all 10 IHook callbacks.
///      Hook developers should inherit this contract and override only the
///      callbacks they need. Each default returns the correct selector so
///      the PoolManager recognizes the callback as handled.
abstract contract BaseHook is IHook {
    /// @notice The PoolManager singleton this hook is bound to.
    IPoolManager public immutable poolManager;

    /// @dev Restricts calls to the PoolManager only.
    modifier onlyPoolManager() {
        require(msg.sender == address(poolManager), "BaseHook: NOT_POOL_MANAGER");
        _;
    }

    constructor(IPoolManager _poolManager) {
        poolManager = _poolManager;
    }

    // ═══════════════ TIER 0+ (View/Analytics) Defaults ═══════════════

    /// @inheritdoc IHook
    function beforeInitialize(
        address, /* sender */
        PoolKey calldata, /* key */
        uint24 /* activeBinId */
    ) external virtual onlyPoolManager returns (bytes4) {
        return IHook.beforeInitialize.selector;
    }

    /// @inheritdoc IHook
    function afterInitialize(
        address, /* sender */
        PoolKey calldata, /* key */
        uint24 /* activeBinId */
    ) external virtual onlyPoolManager returns (bytes4) {
        return IHook.afterInitialize.selector;
    }

    /// @inheritdoc IHook
    function afterSwap(
        address, /* sender */
        PoolKey calldata, /* key */
        bool, /* swapForY */
        uint128, /* amountIn */
        uint128, /* amountOut */
        uint24 /* activeBinId */
    ) external virtual onlyPoolManager returns (bytes4 selector, int128 deltaOverride) {
        return (IHook.afterSwap.selector, int128(0));
    }

    /// @inheritdoc IHook
    function onBinCross(
        PoolKey calldata, /* key */
        uint24, /* fromBinId */
        uint24, /* toBinId */
        bool /* direction */
    ) external virtual onlyPoolManager returns (bytes4) {
        return IHook.onBinCross.selector;
    }

    /// @inheritdoc IHook
    function afterMint(
        address, /* sender */
        PoolKey calldata, /* key */
        uint24[] calldata, /* binIds */
        uint256[] calldata /* amounts */
    ) external virtual onlyPoolManager returns (bytes4) {
        return IHook.afterMint.selector;
    }

    /// @inheritdoc IHook
    function afterBurn(
        address, /* sender */
        PoolKey calldata, /* key */
        uint24[] calldata, /* binIds */
        uint256[] calldata /* amounts */
    ) external virtual onlyPoolManager returns (bytes4) {
        return IHook.afterBurn.selector;
    }

    // ═══════════════ TIER 1+ (Fee Modification) Default ═══════════════

    /// @inheritdoc IHook
    function getDynamicFee(
        PoolKey calldata, /* key */
        bool, /* swapForY */
        uint128 /* amountIn */
    ) external view virtual returns (uint24 fee) {
        return 0; // Default: no dynamic fee override
    }

    // ═══════════════ TIER 2+ (Flow Control) Defaults ═══════════════

    /// @inheritdoc IHook
    function beforeSwap(
        address, /* sender */
        PoolKey calldata, /* key */
        bool, /* swapForY */
        uint128, /* amountIn */
        bytes calldata /* hookData */
    ) external virtual onlyPoolManager returns (bytes4 selector, bool proceed, uint24 feeOverride) {
        return (IHook.beforeSwap.selector, true, 0);
    }

    /// @inheritdoc IHook
    function beforeMint(
        address, /* sender */
        PoolKey calldata, /* key */
        uint24[] calldata, /* binIds */
        uint256[] calldata, /* amounts */
        bytes calldata /* hookData */
    ) external virtual onlyPoolManager returns (bytes4 selector, bool proceed) {
        return (IHook.beforeMint.selector, true);
    }

    /// @inheritdoc IHook
    function beforeBurn(
        address, /* sender */
        PoolKey calldata, /* key */
        uint24[] calldata, /* binIds */
        uint256[] calldata, /* amounts */
        bytes calldata /* hookData */
    ) external virtual onlyPoolManager returns (bytes4 selector, bool proceed) {
        return (IHook.beforeBurn.selector, true);
    }
}
