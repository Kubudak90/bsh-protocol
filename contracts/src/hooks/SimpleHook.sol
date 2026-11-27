// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHook} from "../interfaces/IHook.sol";
import {PoolKey} from "../interfaces/Types.sol";

/// @title SimpleHook
/// @notice A minimal Tier-3 hook that does nothing (pass-through).
contract SimpleHook is IHook {
    bytes4 constant BEFORE_INIT_SELECTOR  = 0xbb1732bb;
    bytes4 constant AFTER_INIT_SELECTOR   = 0x9d03d2a5;
    bytes4 constant BEFORE_SWAP_SELECTOR  = 0xf0adccb6;
    bytes4 constant AFTER_SWAP_SELECTOR   = 0x73493fb3;
    bytes4 constant BEFORE_MINT_SELECTOR  = 0x4203e48c;
    bytes4 constant AFTER_MINT_SELECTOR   = 0xfb62bcfd;
    bytes4 constant BEFORE_BURN_SELECTOR  = 0xa9090aff;
    bytes4 constant AFTER_BURN_SELECTOR   = 0x9e560e95;
    bytes4 constant ON_BIN_CROSS_SELECTOR = 0xcf19f47a;
    bytes4 constant GET_DYNAMIC_FEE_SELECTOR = 0xa22d5c70;

    function beforeInitialize(address, PoolKey calldata, uint24)
        external pure returns (bytes4) { return BEFORE_INIT_SELECTOR; }

    function afterInitialize(address, PoolKey calldata, uint24)
        external pure returns (bytes4) { return AFTER_INIT_SELECTOR; }

    function beforeSwap(address, PoolKey calldata, bool, uint128, bytes calldata)
        external pure returns (bytes4, bool, uint24) { return (BEFORE_SWAP_SELECTOR, true, 0); }

    function afterSwap(address, PoolKey calldata, bool, uint128, uint128, uint24)
        external pure returns (bytes4, int128) { return (AFTER_SWAP_SELECTOR, 0); }

    function beforeMint(address, PoolKey calldata, uint24[] calldata, uint256[] calldata, bytes calldata)
        external pure returns (bytes4, bool) { return (BEFORE_MINT_SELECTOR, true); }

    function afterMint(address, PoolKey calldata, uint24[] calldata, uint256[] calldata)
        external pure returns (bytes4) { return AFTER_MINT_SELECTOR; }

    function beforeBurn(address, PoolKey calldata, uint24[] calldata, uint256[] calldata, bytes calldata)
        external pure returns (bytes4, bool) { return (BEFORE_BURN_SELECTOR, true); }

    function afterBurn(address, PoolKey calldata, uint24[] calldata, uint256[] calldata)
        external pure returns (bytes4) { return AFTER_BURN_SELECTOR; }

    function onBinCross(PoolKey calldata, uint24, uint24, bool)
        external pure returns (bytes4) { return ON_BIN_CROSS_SELECTOR; }

    function getDynamicFee(PoolKey calldata, bool, uint128)
        external pure returns (uint24) { return 0; }
}
