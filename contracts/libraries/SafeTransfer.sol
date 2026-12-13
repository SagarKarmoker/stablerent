// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @notice Safe ERC-20 transfers tolerating USDT-style tokens that return no bool.
library SafeTransfer {
    error SafeTransferFailed(address token, address from, address to, uint256 amount);

    function safeTransfer(address token, address to, uint256 amount) internal {
        _call(token, abi.encodeWithSignature("transfer(address,uint256)", to, amount), address(0), to, amount);
    }

    function safeTransferFrom(address token, address from, address to, uint256 amount) internal {
        _call(
            token, abi.encodeWithSignature("transferFrom(address,address,uint256)", from, to, amount), from, to, amount
        );
    }

    function _call(address token, bytes memory data, address from, address to, uint256 amount) private {
        (bool success, bytes memory returndata) = token.call(data);
        if (!success) revert SafeTransferFailed(token, from, to, amount);
        // No return value (USDT-style) or explicit true are both accepted.
        if (returndata.length > 0) {
            bool ok = abi.decode(returndata, (bool));
            if (!ok) revert SafeTransferFailed(token, from, to, amount);
        }
    }
}
