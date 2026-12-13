// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScaledTokenBase, IPoolIndexSource} from "./ScaledTokenBase.sol";
import {WadRayMath} from "../libraries/WadRayMath.sol";

/// @notice aToken-style receipt token with scaled balances (balanceOf = scaled x liquidity index).
contract ReceiptToken is ScaledTokenBase {
    constructor(string memory name_, string memory symbol_, address underlying_, uint8 decimals_)
        ScaledTokenBase(name_, symbol_, underlying_, decimals_)
    {}

    function _index() internal view override returns (uint256) {
        if (pool == address(0)) return WadRayMath.RAY;
        return IPoolIndexSource(pool).getLiquidityIndex(underlying);
    }
}
