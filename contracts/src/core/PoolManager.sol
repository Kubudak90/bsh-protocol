// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPoolManager} from "../interfaces/IPoolManager.sol";
import {ILockCallback} from "../interfaces/ILockCallback.sol";
import {IHook} from "../interfaces/IHook.sol";
import {PoolKey} from "../interfaces/Types.sol";
import {PoolKeyLib} from "../libraries/PoolKeyLib.sol";
import {SafeCast} from "../libraries/SafeCast.sol";
import {BinMath} from "../libraries/BinMath.sol";
import {BinEngine} from "./BinEngine.sol";
import {BinBitmap} from "./BinBitmap.sol";
import {FeeCalculator} from "./FeeCalculator.sol";
import {FlashAccounting} from "./FlashAccounting.sol";
import {HookFlags} from "../hooks/HookFlags.sol";

/// @title PoolManager
/// @notice BSH Protocol singleton: all pools live in one contract.
/// @dev Manages pool lifecycle, lock mechanism, swap/mint/burn dispatch,
///      flash accounting, hook callbacks, and protocol fees.
///
///      All mutative pool operations (swap, mint, burn) must be called
///      inside a lock() callback. Flash accounting via EIP-1153 transient
///      storage ensures all token deltas net to zero before the lock releases.
contract PoolManager is IPoolManager {
    using PoolKeyLib for PoolKey;
    using BinEngine for BinEngine.PoolState;
    using BinBitmap for BinBitmap.Bitmap;
    using SafeCast for uint256;

    // ═══════════════════ STATE ═══════════════════

    /// @notice Pool state keyed by pool ID.
    mapping(bytes32 poolId => BinEngine.PoolState) internal pools;

    /// @notice Pool key storage for reverse lookups.
    mapping(bytes32 poolId => PoolKey) internal poolKeys;

    /// @notice Tracks which pools exist.
    mapping(bytes32 poolId => bool) internal poolExists;

    /// @notice Current locker address. Zero means no lock is active.
    address public currentLocker;

    /// @notice Tracks re-entrant hook call depth. Max depth = 1.
    uint8 public hookCallDepth;

    /// @notice Governance address (multisig/timelock).
    address public governance;

    /// @notice Global protocol fee: share of swap fees taken by protocol (0-2500 = 0%-25% of fee).
    uint24 public globalProtocolFee;

    /// @notice Accumulated protocol fees per token, withdrawable by governance.
    mapping(address token => uint256) public protocolFees;

    /// @notice Emergency pause flag.
    bool public paused;

    /// @dev Tokens touched during the current lock. Used for settlement verification.
    address[] internal _touchedTokens;

    /// @dev Mapping to check if token was already added to _touchedTokens.
    mapping(address token => bool) internal _tokenTouched;

    // ═══════════════════ CONSTANTS ═══════════════════

    uint8 constant MAX_HOOK_CALL_DEPTH = 1;
    uint24 constant MAX_PROTOCOL_FEE = 2500;

    // ═══════════════════ EVENTS ═══════════════════

    event ProtocolFeeUpdated(uint24 oldFee, uint24 newFee);
    event ProtocolFeeCollected(address indexed token, address indexed to, uint256 amount);
    event Paused(address indexed by);
    event Unpaused(address indexed by);
    event GovernanceTransferred(address indexed oldGovernance, address indexed newGovernance);

    // ═══════════════════ MODIFIERS ═══════════════════

    modifier onlyDuringLock() {
        require(currentLocker != address(0), "PM: NOT_LOCKED");
        _;
    }

    modifier notPaused() {
        require(!paused, "PM: PAUSED");
        _;
    }

    modifier onlyGovernance() {
        require(msg.sender == governance, "PM: NOT_GOVERNANCE");
        _;
    }

    // ═══════════════════ CONSTRUCTOR ═══════════════════

    constructor(address _governance) {
        require(_governance != address(0), "PM: ZERO_GOVERNANCE");
        governance = _governance;
    }

    // ═══════════════════ POOL LIFECYCLE ═══════════════════

    /// @inheritdoc IPoolManager
    function initialize(
        PoolKey calldata key,
        uint24 activeBinId,
        uint24 baseFee
    ) external notPaused returns (bytes32 poolId) {
        // 1. Validate PoolKey
        PoolKey memory keyMem = key;
        keyMem.validate();
        require(baseFee >= 1 && baseFee <= 10000, "PM: INVALID_BASE_FEE");

        // 2. Validate hook flags if hook is set
        if (key.hook != address(0)) {
            HookFlags.validateFlags(key.hook);
        }

        // 3. Compute poolId
        poolId = keyMem.toId();
        require(!pools[poolId].initialized, "PM: ALREADY_INITIALIZED");

        // 4. Call hook.beforeInitialize if enabled
        if (key.hook != address(0) && HookFlags.hasBeforeInitialize(key.hook)) {
            bytes4 sel = IHook(key.hook).beforeInitialize(msg.sender, key, activeBinId);
            require(sel == IHook.beforeInitialize.selector, "PM: INVALID_HOOK_RETURN");
        }

        // 5. Initialize pool state
        pools[poolId].activeBinId = activeBinId;
        pools[poolId].baseFee = baseFee;
        pools[poolId].protocolFee = globalProtocolFee;
        pools[poolId].initialized = true;

        // 6. Store pool key
        poolKeys[poolId] = key;
        poolExists[poolId] = true;

        // 7. Call hook.afterInitialize if enabled
        if (key.hook != address(0) && HookFlags.hasAfterInitialize(key.hook)) {
            bytes4 sel = IHook(key.hook).afterInitialize(msg.sender, key, activeBinId);
            require(sel == IHook.afterInitialize.selector, "PM: INVALID_HOOK_RETURN");
        }

        // 8. Emit
        emit PoolInitialized(poolId, key.tokenX, key.tokenY, key.binStep, activeBinId, baseFee, key.hook);
    }

    // ═══════════════════ LOCK MECHANISM ═══════════════════

    /// @inheritdoc IPoolManager
    function lock(bytes calldata data) external notPaused returns (bytes memory result) {
        require(currentLocker == address(0), "PM: ALREADY_LOCKED");
        currentLocker = msg.sender;

        result = ILockCallback(msg.sender).lockCallback(data);

        FlashAccounting.verifyAllSettled(_touchedTokens);
        _clearTouchedTokens();
        currentLocker = address(0);
    }

    // ═══════════════════ SWAP ═══════════════════

    /// @dev Intermediate swap state to avoid stack-too-deep.
    struct SwapState {
        bytes32 poolId;
        uint24 activeBinBefore;
        uint24 effectiveFee;
        uint128 amountOut;
        uint24 binsCrossed;
    }

    /// @inheritdoc IPoolManager
    function swap(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        bytes calldata hookData
    ) external onlyDuringLock returns (int128 deltaX, int128 deltaY) {
        require(amountIn > 0, "PM: ZERO_AMOUNT");

        SwapState memory s;
        s.poolId = _computePoolId(key);
        require(pools[s.poolId].initialized, "PM: POOL_NOT_INITIALIZED");

        s.activeBinBefore = pools[s.poolId].activeBinId;
        s.effectiveFee = _resolveSwapFee(key, swapForY, amountIn, hookData, pools[s.poolId].baseFee);

        (s.amountOut, s.binsCrossed) = pools[s.poolId].swap(key.binStep, swapForY, amountIn, s.effectiveFee);
        require(s.amountOut > 0, "PM: ZERO_OUTPUT");

        _collectSwapProtocolFee(key, swapForY, amountIn, s.effectiveFee, pools[s.poolId].protocolFee);

        (deltaX, deltaY) = _applySwapDeltas(key, swapForY, amountIn, s.amountOut);

        (deltaX, deltaY) = _afterSwapHook(key, swapForY, amountIn, s.amountOut, pools[s.poolId].activeBinId, deltaX, deltaY);

        _notifyBinCross(key, s.activeBinBefore, pools[s.poolId].activeBinId, s.binsCrossed, swapForY);

        emit Swap(s.poolId, currentLocker, swapForY, amountIn, s.amountOut, pools[s.poolId].activeBinId);
    }

    // ═══════════════════ MINT ═══════════════════

    /// @inheritdoc IPoolManager
    function mint(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external onlyDuringLock returns (int128 deltaX, int128 deltaY) {
        require(binIds.length > 0 && binIds.length == amounts.length, "PM: INVALID_ARRAYS");

        bytes32 poolId = _computePoolId(key);
        BinEngine.PoolState storage pool = pools[poolId];
        require(pool.initialized, "PM: POOL_NOT_INITIALIZED");

        // Hook: beforeMint
        _beforeMintHook(key, binIds, amounts, hookData);

        // Execute mint
        (uint128 amountX, uint128 amountY) = pool.mint(key.binStep, binIds, amounts);

        // Flash accounting: user owes tokens to pool (positive)
        deltaX = SafeCast.toInt128(amountX);
        deltaY = SafeCast.toInt128(amountY);
        _updateDeltas(key.tokenX, key.tokenY, int256(deltaX), int256(deltaY));

        // Hook: afterMint
        _afterMintHook(key, binIds, amounts);

        emit Mint(poolId, currentLocker, binIds, amounts, amountX, amountY);
    }

    // ═══════════════════ BURN ═══════════════════

    /// @inheritdoc IPoolManager
    function burn(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external onlyDuringLock returns (int128 deltaX, int128 deltaY) {
        require(binIds.length > 0 && binIds.length == amounts.length, "PM: INVALID_ARRAYS");

        bytes32 poolId = _computePoolId(key);
        BinEngine.PoolState storage pool = pools[poolId];
        require(pool.initialized, "PM: POOL_NOT_INITIALIZED");

        // Hook: beforeBurn
        _beforeBurnHook(key, binIds, amounts, hookData);

        // Execute burn
        (uint128 amountX, uint128 amountY) = pool.burn(binIds, amounts);

        // Flash accounting: pool owes tokens to user (negative)
        deltaX = -SafeCast.toInt128(amountX);
        deltaY = -SafeCast.toInt128(amountY);
        _updateDeltas(key.tokenX, key.tokenY, int256(deltaX), int256(deltaY));

        // Hook: afterBurn
        _afterBurnHook(key, binIds, amounts);

        emit Burn(poolId, currentLocker, binIds, amounts, amountX, amountY);
    }

    // ═══════════════════ SETTLEMENT ═══════════════════

    /// @inheritdoc IPoolManager
    function settle(address token) external onlyDuringLock returns (uint256 paid) {
        int256 currentDelta = FlashAccounting.getCurrencyDelta(token);
        require(currentDelta > 0, "PM: NOTHING_TO_SETTLE");
        paid = uint256(currentDelta);
        FlashAccounting.setDelta(token, 0);
    }

    /// @inheritdoc IPoolManager
    function take(address token, address to, uint256 amount) external onlyDuringLock {
        require(to != address(0), "PM: ZERO_RECIPIENT");
        require(amount > 0, "PM: ZERO_AMOUNT");

        int256 currentDelta = FlashAccounting.getCurrencyDelta(token);
        require(currentDelta < 0, "PM: NOTHING_TO_TAKE");
        require(uint256(-currentDelta) >= amount, "PM: TAKE_EXCEEDS_DELTA");

        FlashAccounting.updateDelta(token, int256(amount));
        _transferOut(token, to, amount);
    }

    // ═══════════════════ VIEW FUNCTIONS ═══════════════════

    /// @inheritdoc IPoolManager
    function getPool(bytes32 poolId)
        external
        view
        returns (uint24 activeBinId, uint24 baseFee, uint24 protocolFee, bool initialized)
    {
        BinEngine.PoolState storage pool = pools[poolId];
        return (pool.activeBinId, pool.baseFee, pool.protocolFee, pool.initialized);
    }

    /// @inheritdoc IPoolManager
    function getBin(bytes32 poolId, uint24 binId)
        external
        view
        returns (uint128 reserveX, uint128 reserveY, uint256 totalSupply)
    {
        BinEngine.Bin storage bin = pools[poolId].bins[binId];
        return (bin.reserveX, bin.reserveY, bin.totalSupply);
    }

    /// @notice Get the PoolKey for a given pool ID.
    function getPoolKey(bytes32 poolId) external view returns (PoolKey memory) {
        require(poolExists[poolId], "PM: POOL_NOT_FOUND");
        return poolKeys[poolId];
    }

    // ═══════════════════ GOVERNANCE ═══════════════════

    /// @notice Set the global protocol fee (0-2500 = 0%-25% of swap fee).
    function setProtocolFee(uint24 fee) external onlyGovernance {
        require(fee <= MAX_PROTOCOL_FEE, "PM: PROTOCOL_FEE_TOO_HIGH");
        emit ProtocolFeeUpdated(globalProtocolFee, fee);
        globalProtocolFee = fee;
    }

    /// @notice Collect accumulated protocol fees.
    function collectProtocolFee(address token, address to) external onlyGovernance {
        require(to != address(0), "PM: ZERO_RECIPIENT");
        uint256 amount = protocolFees[token];
        require(amount > 0, "PM: NO_FEES_TO_COLLECT");
        protocolFees[token] = 0;
        _transferOut(token, to, amount);
        emit ProtocolFeeCollected(token, to, amount);
    }

    /// @notice Pause all pool operations (emergency).
    function emergencyPause() external onlyGovernance {
        require(!paused, "PM: ALREADY_PAUSED");
        paused = true;
        emit Paused(msg.sender);
    }

    /// @notice Unpause pool operations.
    function unpause() external onlyGovernance {
        require(paused, "PM: NOT_PAUSED");
        paused = false;
        emit Unpaused(msg.sender);
    }

    /// @notice Transfer governance to a new address.
    function transferGovernance(address newGovernance) external onlyGovernance {
        require(newGovernance != address(0), "PM: ZERO_GOVERNANCE");
        emit GovernanceTransferred(governance, newGovernance);
        governance = newGovernance;
    }

    // ═══════════════════ INTERNAL: Swap Helpers ═══════════════════

    /// @dev Resolve the effective swap fee, calling beforeSwap and getDynamicFee hooks.
    function _resolveSwapFee(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        bytes calldata hookData,
        uint24 baseFee
    ) internal returns (uint24 effectiveFee) {
        effectiveFee = baseFee;

        // beforeSwap (Tier 2+): may reject or override fee
        if (key.hook != address(0) && HookFlags.hasBeforeSwap(key.hook)) {
            _incrementHookDepth();
            (bytes4 sel, bool proceed, uint24 feeOverride) = IHook(key.hook).beforeSwap(
                currentLocker, key, swapForY, amountIn, hookData
            );
            _decrementHookDepth();
            require(sel == IHook.beforeSwap.selector, "PM: INVALID_HOOK_RETURN");
            require(proceed, "PM: SWAP_REJECTED_BY_HOOK");
            if (feeOverride > 0) effectiveFee = feeOverride;
        }

        // getDynamicFee (Tier 1+): overrides base fee
        if (key.hook != address(0) && HookFlags.hasGetDynamicFee(key.hook)) {
            uint24 dynamicFee = IHook(key.hook).getDynamicFee(key, swapForY, amountIn);
            if (dynamicFee > 0) effectiveFee = dynamicFee;
        }
    }

    /// @dev Collect protocol fee from a swap.
    function _collectSwapProtocolFee(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        uint24 effectiveFee,
        uint24 poolProtocolFee
    ) internal {
        if (poolProtocolFee == 0) return;
        uint256 totalFeeAmount = (uint256(amountIn) * uint256(effectiveFee)) / 10_000;
        uint256 pFee = (totalFeeAmount * uint256(poolProtocolFee)) / 10_000;
        if (pFee > 0) {
            address feeToken = swapForY ? key.tokenX : key.tokenY;
            protocolFees[feeToken] += pFee;
        }
    }

    /// @dev Apply swap deltas to flash accounting.
    function _applySwapDeltas(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        uint128 amountOut
    ) internal returns (int128 deltaX, int128 deltaY) {
        if (swapForY) {
            deltaX = int128(amountIn);
            deltaY = -int128(amountOut);
        } else {
            deltaX = -int128(amountOut);
            deltaY = int128(amountIn);
        }
        _updateDeltas(key.tokenX, key.tokenY, int256(deltaX), int256(deltaY));
    }

    /// @dev Call afterSwap hook and apply Tier 3 delta override if any.
    function _afterSwapHook(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        uint128 amountOut,
        uint24 newActiveBin,
        int128 deltaX,
        int128 deltaY
    ) internal returns (int128, int128) {
        if (key.hook == address(0) || !HookFlags.hasAfterSwap(key.hook)) {
            return (deltaX, deltaY);
        }

        _incrementHookDepth();
        (bytes4 sel, int128 deltaOverride) = IHook(key.hook).afterSwap(
            currentLocker, key, swapForY, amountIn, amountOut, newActiveBin
        );
        _decrementHookDepth();
        require(sel == IHook.afterSwap.selector, "PM: INVALID_HOOK_RETURN");

        if (deltaOverride != 0) {
            require(HookFlags.hasAfterSwapReturnDelta(key.hook), "PM: DELTA_OVERRIDE_NOT_ALLOWED");
            if (swapForY) {
                FlashAccounting.updateDelta(key.tokenY, int256(deltaOverride));
                deltaY += deltaOverride;
            } else {
                FlashAccounting.updateDelta(key.tokenX, int256(deltaOverride));
                deltaX += deltaOverride;
            }
        }
        return (deltaX, deltaY);
    }

    /// @dev Notify hook of bin crossing.
    function _notifyBinCross(
        PoolKey calldata key,
        uint24 fromBin,
        uint24 toBin,
        uint24 binsCrossed,
        bool swapForY
    ) internal {
        if (binsCrossed == 0 || key.hook == address(0) || !HookFlags.hasOnBinCross(key.hook)) return;
        bool direction = !swapForY;
        _incrementHookDepth();
        bytes4 sel = IHook(key.hook).onBinCross(key, fromBin, toBin, direction);
        _decrementHookDepth();
        require(sel == IHook.onBinCross.selector, "PM: INVALID_HOOK_RETURN");
    }

    // ═══════════════════ INTERNAL: Mint/Burn Hook Helpers ═══════════════════

    function _beforeMintHook(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) internal {
        if (key.hook == address(0) || !HookFlags.hasBeforeMint(key.hook)) return;
        _incrementHookDepth();
        (bytes4 sel, bool proceed) = IHook(key.hook).beforeMint(
            currentLocker, key, binIds, amounts, hookData
        );
        _decrementHookDepth();
        require(sel == IHook.beforeMint.selector, "PM: INVALID_HOOK_RETURN");
        require(proceed, "PM: MINT_REJECTED_BY_HOOK");
    }

    function _afterMintHook(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) internal {
        if (key.hook == address(0) || !HookFlags.hasAfterMint(key.hook)) return;
        _incrementHookDepth();
        bytes4 sel = IHook(key.hook).afterMint(currentLocker, key, binIds, amounts);
        _decrementHookDepth();
        require(sel == IHook.afterMint.selector, "PM: INVALID_HOOK_RETURN");
    }

    function _beforeBurnHook(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) internal {
        if (key.hook == address(0) || !HookFlags.hasBeforeBurn(key.hook)) return;
        _incrementHookDepth();
        (bytes4 sel, bool proceed) = IHook(key.hook).beforeBurn(
            currentLocker, key, binIds, amounts, hookData
        );
        _decrementHookDepth();
        require(sel == IHook.beforeBurn.selector, "PM: INVALID_HOOK_RETURN");
        require(proceed, "PM: BURN_REJECTED_BY_HOOK");
    }

    function _afterBurnHook(
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) internal {
        if (key.hook == address(0) || !HookFlags.hasAfterBurn(key.hook)) return;
        _incrementHookDepth();
        bytes4 sel = IHook(key.hook).afterBurn(currentLocker, key, binIds, amounts);
        _decrementHookDepth();
        require(sel == IHook.afterBurn.selector, "PM: INVALID_HOOK_RETURN");
    }

    // ═══════════════════ INTERNAL: Shared Helpers ═══════════════════

    function _computePoolId(PoolKey calldata key) internal pure returns (bytes32) {
        return PoolKey(key.tokenX, key.tokenY, key.binStep, key.hook).toId();
    }

    function _updateDeltas(address tokenX, address tokenY, int256 dx, int256 dy) internal {
        FlashAccounting.updateDelta(tokenX, dx);
        FlashAccounting.updateDelta(tokenY, dy);
        _touchToken(tokenX);
        _touchToken(tokenY);
    }

    function _incrementHookDepth() internal {
        hookCallDepth++;
        require(hookCallDepth <= MAX_HOOK_CALL_DEPTH, "PM: HOOK_DEPTH_EXCEEDED");
    }

    function _decrementHookDepth() internal {
        hookCallDepth--;
    }

    function _touchToken(address token) internal {
        if (!_tokenTouched[token]) {
            _tokenTouched[token] = true;
            _touchedTokens.push(token);
        }
    }

    function _clearTouchedTokens() internal {
        for (uint256 i = 0; i < _touchedTokens.length; i++) {
            _tokenTouched[_touchedTokens[i]] = false;
        }
        delete _touchedTokens;
    }

    function _transferOut(address token, address to, uint256 amount) internal {
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSelector(0xa9059cbb, to, amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "PM: TRANSFER_FAILED");
    }
}
