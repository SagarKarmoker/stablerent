// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ERC20} from "./ERC20.sol";
import {Ownable} from "../utils/Ownable.sol";
import {WadRayMath} from "../libraries/WadRayMath.sol";

interface IPoolIndexSource {
    function getLiquidityIndex(address asset) external view returns (uint256);
    function getVariableBorrowIndex(address asset) external view returns (uint256);
}

/// @notice Shared scaled-balance logic for receipt / debt tokens.
/// Balances are stored scaled (balance / index); `balanceOf` applies the (projected)
/// pool index. Mint/burn/transferScaled are gated to the pool.
/// External ERC-20 transfers are disabled in MVP: moving a position must go through
/// the pool (documented deviation, keeps reward/HF accounting consistent).
abstract contract ScaledTokenBase is ERC20, Ownable {
    error OnlyPool(address caller);
    error PoolAlreadySet();
    error InsufficientScaledBalance(address account, uint256 available, uint256 required);
    error LedgerTransferDisabled();

    address public pool;
    address public immutable underlying;

    mapping(address => uint256) public scaledBalanceOf;
    uint256 public totalScaledSupply;

    event PoolSet(address indexed pool);

    constructor(string memory name_, string memory symbol_, address underlying_, uint8 decimals_)
        ERC20(name_, symbol_, decimals_)
    {
        underlying = underlying_;
    }

    modifier onlyPool() {
        if (msg.sender != pool || pool == address(0)) revert OnlyPool(msg.sender);
        _;
    }

    /// @notice One-time wiring by the owner (pool did not exist at token deploy time).
    function setPool(address pool_) external onlyOwner {
        if (pool != address(0)) revert PoolAlreadySet();
        if (pool_ == address(0)) revert InvalidRecipient();
        pool = pool_;
        emit PoolSet(pool_);
    }

    function _index() internal view virtual returns (uint256);

    function balanceOf(address account) public view override returns (uint256) {
        return WadRayMath.rayMul(scaledBalanceOf[account], _index());
    }

    function totalSupply() public view override returns (uint256) {
        return WadRayMath.rayMul(totalScaledSupply, _index());
    }

    function mintScaled(address user, uint256 scaledAmount) external onlyPool {
        scaledBalanceOf[user] += scaledAmount;
        totalScaledSupply += scaledAmount;
        emit Transfer(address(0), user, WadRayMath.rayMul(scaledAmount, _index()));
    }

    function burnScaled(address user, uint256 scaledAmount) external onlyPool {
        uint256 bal = scaledBalanceOf[user];
        if (bal < scaledAmount) revert InsufficientScaledBalance(user, bal, scaledAmount);
        scaledBalanceOf[user] = bal - scaledAmount;
        totalScaledSupply -= scaledAmount;
        emit Transfer(user, address(0), WadRayMath.rayMul(scaledAmount, _index()));
    }

    function transferScaled(address from, address to, uint256 scaledAmount) external onlyPool {
        uint256 bal = scaledBalanceOf[from];
        if (bal < scaledAmount) revert InsufficientScaledBalance(from, bal, scaledAmount);
        scaledBalanceOf[from] = bal - scaledAmount;
        scaledBalanceOf[to] += scaledAmount;
        emit Transfer(from, to, WadRayMath.rayMul(scaledAmount, _index()));
    }

    function transfer(address, uint256) public pure override returns (bool) {
        revert LedgerTransferDisabled();
    }

    function transferFrom(address, address, uint256) public pure override returns (bool) {
        revert LedgerTransferDisabled();
    }
}
