// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ERC20} from "./ERC20.sol";

/// @notice SRENT reward token: fixed supply minted once at construction to the
/// RewardDistributor (reward budget) and treasury. No mint function exists.
contract SrentToken is ERC20 {
    constructor(address distributor, address treasury, uint256 distributorAmount, uint256 treasuryAmount)
        ERC20("StableRent Token", "SRENT", 18)
    {
        if (distributor != address(0) && distributorAmount > 0) _mint(distributor, distributorAmount);
        if (treasury != address(0) && treasuryAmount > 0) _mint(treasury, treasuryAmount);
    }
}
