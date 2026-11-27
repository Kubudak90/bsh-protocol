// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title SafeERC20
/// @notice Minimal SafeERC20 for non-standard tokens (e.g. USDT that returns nothing).
library SafeERC20 {
    function safeTransfer(address token, address to, uint256 amount) internal {
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSelector(0xa9059cbb, to, amount)
        );
        if (!success) revert("SafeERC20: TRANSFER_FAILED");
        if (data.length > 0) {
            if (!abi.decode(data, (bool))) revert("SafeERC20: TRANSFER_FALSE");
        }
    }

    function safeTransferFrom(address token, address from, address to, uint256 amount) internal {
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSelector(0x23b872dd, from, to, amount)
        );
        if (!success) revert("SafeERC20: TRANSFER_FROM_FAILED");
        if (data.length > 0) {
            if (!abi.decode(data, (bool))) revert("SafeERC20: TRANSFER_FROM_FALSE");
        }
    }
}
