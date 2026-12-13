// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {WadRayMath} from "../libraries/WadRayMath.sol";

interface IPoolIndexSource {
    function getLiquidityIndex(address asset) external view returns (uint256);
    function getVariableBorrowIndex(address asset) external view returns (uint256);
}

/// @notice Shared scaled-balance logic for receipt / debt tokens, built on OpenZeppelin ERC20 + Ownable.
/// Balances are stored scaled (balance / index); `balanceOf` applies the (projected) pool index.
/// The scaled mapping is authoritative: mint/burn/transferScaled update it and emit standard
/// Transfer events, while OZ's nominal _balances ledger is deliberately bypassed (_update always
/// reverts) because nominal balances drift from index-scaled amounts as the index moves —
/// mirroring them via _mint/_burn would revert on burn after interest accrues. External transfers
/// are disabled — moving a position must go through the pool-gated scaled ledger (keeps reward/HF
/// accounting consistent). This is the one place a hand-written ledger remains: OZ ERC20 storage
/// is nominal, not index-scaled, so it cannot express balanceOf = scaled x index directly.
abstract contract ScaledTokenBase is ERC20, Ownable {
    error OnlyPool(address caller);
    error PoolAlreadySet();
    error InsufficientScaledBalance(address account, uint256 available, uint256 required);
    error LedgerTransferDisabled();
    error InvalidRecipient();

    address public pool;
    address public immutable underlying;
    uint8 private immutable _decimalsValue;

    mapping(address => uint256) public scaledBalanceOf;
    uint256 public totalScaledSupply;

    event PoolSet(address indexed pool);

    constructor(string memory name_, string memory symbol_, address underlying_, uint8 decimals_)
        ERC20(name_, symbol_)
        Ownable(msg.sender)
    {
        underlying = underlying_;
        _decimalsValue = decimals_;
    }

    function decimals() public view override returns (uint8) {
        return _decimalsValue;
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
        if (user == address(0)) revert InvalidRecipient();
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
        if (to == address(0)) revert InvalidRecipient();
        uint256 bal = scaledBalanceOf[from];
        if (bal < scaledAmount) revert InsufficientScaledBalance(from, bal, scaledAmount);
        scaledBalanceOf[from] = bal - scaledAmount;
        scaledBalanceOf[to] += scaledAmount;
        emit Transfer(from, to, WadRayMath.rayMul(scaledAmount, _index()));
    }

    /// @dev All nominal transfers disabled (including mint/burn — scaled ops bypass OZ _mint/_burn
    /// and maintain the scaled ledger + Transfer events themselves; see contract notice).
    function _update(address, address, uint256) internal pure override {
        revert LedgerTransferDisabled();
    }

    /// @notice Approvals are meaningless for non-transferable scaled tokens — fail loudly instead
    /// of returning a spendable-looking allowance (audit C-08).
    function approve(address, uint256) public pure override returns (bool) {
        revert LedgerTransferDisabled();
    }

    function allowance(address, address) public pure override returns (uint256) {
        return 0;
    }
}
