// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {WadRayMath} from "./libraries/WadRayMath.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

interface IReceiptTokenView {
    function scaledBalanceOf(address user) external view returns (uint256);
    function totalScaledSupply() external view returns (uint256);
    function underlying() external view returns (address);
}

/// @notice Streamed SRENT emissions per supplied asset, indexed by scaled supply balance
/// (doc 03 §7). The pool calls `settle` before any scaled-balance change.
contract RewardDistributor is Ownable, ReentrancyGuard {
    error ZeroAddress();
    error OnlyPool(address caller);
    error NothingToClaim(address user, address asset);
    error RewardsExhausted(uint256 required, uint256 available);
    error AssetNotRegistered(address asset);
    error PoolAlreadySet();
    error RewardTokenAlreadySet();
    error ReceiptUnderlyingMismatch(address asset, address receiptToken);
    error EmissionRateTooLarge(uint256 rate);

    address public pool;
    address public rewardToken; // SRENT

    mapping(address => address) public receiptTokens; // asset -> receipt token
    address[] public assets;

    mapping(address => uint256) public emissionRate; // SRENT (wad) per second
    mapping(address => uint256) public rewardIndex; // ray, per scaled unit
    mapping(address => uint256) public lastRewardUpdate;
    mapping(address => mapping(address => uint256)) public userRewardIndex;
    mapping(address => mapping(address => uint256)) public accruedRewards; // user -> asset -> amount

    event PoolSet(address indexed pool);
    event RewardTokenSet(address indexed rewardToken);
    event AssetRegistered(address indexed asset, address indexed receiptToken);
    event EmissionRateUpdated(address indexed asset, uint256 indexed rate);
    event RewardClaimed(address indexed user, address indexed asset, uint256 amount);
    event Settled(address indexed user, address indexed asset, uint256 accrued);

    constructor(address pool_, address rewardToken_) Ownable(msg.sender) {
        pool = pool_;
        rewardToken = rewardToken_;
    }

    modifier onlyPool() {
        if (msg.sender != pool || pool == address(0)) revert OnlyPool(msg.sender);
        _;
    }

    function setPool(address pool_) external onlyOwner {
        if (pool != address(0)) revert PoolAlreadySet(); // one-time wiring (audit M-4/C-06)
        if (pool_ == address(0)) revert ZeroAddress();
        pool = pool_;
        emit PoolSet(pool_);
    }

    function setRewardToken(address rewardToken_) external onlyOwner {
        if (rewardToken != address(0)) revert RewardTokenAlreadySet(); // one-time wiring (audit M-4/C-06)
        if (rewardToken_ == address(0)) revert ZeroAddress();
        rewardToken = rewardToken_;
        emit RewardTokenSet(rewardToken_);
    }

    function registerAsset(address asset, address receiptToken_) external onlyOwner {
        if (asset == address(0) || receiptToken_ == address(0)) revert ZeroAddress();
        if (IReceiptTokenView(receiptToken_).underlying() != asset) {
            revert ReceiptUnderlyingMismatch(asset, receiptToken_);
        }
        if (receiptTokens[asset] != address(0)) _updateIndex(asset); // settle elapsed period on old token first (audit M-4)
        if (receiptTokens[asset] == address(0)) {
            assets.push(asset);
            rewardIndex[asset] = WadRayMath.RAY;
            lastRewardUpdate[asset] = block.timestamp;
        }
        receiptTokens[asset] = receiptToken_;
        emit AssetRegistered(asset, receiptToken_);
    }

    function assetCount() external view returns (uint256) {
        return assets.length;
    }

    function setEmissionRate(address asset, uint256 rate) external onlyOwner {
        if (rate > 1_000_000e18) revert EmissionRateTooLarge(rate); // sanity bound vs overflow/budget blowout
        if (receiptTokens[asset] == address(0)) revert AssetNotRegistered(asset);
        _updateIndex(asset); // settle index at old rate first
        emissionRate[asset] = rate;
        lastRewardUpdate[asset] = block.timestamp;
        emit EmissionRateUpdated(asset, rate);
    }

    /// @notice Hypothetical reward index now (no state change).
    function rewardIndexNow(address asset) public view returns (uint256) {
        uint256 index = rewardIndex[asset];
        if (index == 0) index = WadRayMath.RAY;
        uint256 rate = emissionRate[asset];
        uint256 last = lastRewardUpdate[asset];
        if (rate == 0 || last == 0 || receiptTokens[asset] == address(0)) return index;
        uint256 totalScaled = IReceiptTokenView(receiptTokens[asset]).totalScaledSupply();
        if (totalScaled == 0) return index; // emissions pause at zero supply
        uint256 dt = block.timestamp - last;
        if (dt == 0) return index;
        // emissionRate is wad SRENT/sec; scaled balances are underlying units.
        // index delta (ray) = rate * dt * RAY / totalScaled
        return index + (rate * dt * WadRayMath.RAY) / totalScaled;
    }

    function pendingRewards(address user, address asset) public view returns (uint256) {
        uint256 pending = accruedRewards[user][asset];
        address receipt = receiptTokens[asset];
        if (receipt == address(0)) return pending;
        uint256 scaled = IReceiptTokenView(receipt).scaledBalanceOf(user);
        if (scaled == 0) return pending;
        uint256 indexNow = rewardIndexNow(asset);
        uint256 userIndex = userRewardIndex[user][asset];
        if (userIndex == 0) userIndex = WadRayMath.RAY;
        if (indexNow <= userIndex) return pending;
        return pending + WadRayMath.rayMul(scaled, indexNow - userIndex);
    }

    function _updateIndex(address asset) internal {
        address receipt = receiptTokens[asset];
        if (receipt == address(0)) return;
        if (rewardIndex[asset] == 0) rewardIndex[asset] = WadRayMath.RAY;
        uint256 last = lastRewardUpdate[asset];
        if (last == 0) {
            lastRewardUpdate[asset] = block.timestamp;
            return;
        }
        uint256 dt = block.timestamp - last;
        if (dt == 0) return;
        lastRewardUpdate[asset] = block.timestamp;
        uint256 rate = emissionRate[asset];
        if (rate == 0) return;
        uint256 totalScaled = IReceiptTokenView(receipt).totalScaledSupply();
        if (totalScaled == 0) return; // pause: no retroactive credit
        rewardIndex[asset] += Math.mulDiv(Math.mulDiv(rate, dt, 1), WadRayMath.RAY, totalScaled); // overflow-safe delta (audit L-4)
    }

    /// @notice Pool hook: crystallise pending rewards before a scaled-balance change.
    function settle(address user, address asset) external onlyPool nonReentrant {
        _settle(user, asset);
    }

    function _settle(address user, address asset) internal {
        if (receiptTokens[asset] == address(0)) return;
        _updateIndex(asset);
        uint256 index = rewardIndex[asset];
        uint256 userIndex = userRewardIndex[user][asset];
        if (userIndex == 0) userIndex = WadRayMath.RAY;
        uint256 scaled = IReceiptTokenView(receiptTokens[asset]).scaledBalanceOf(user);
        uint256 delta = 0;
        if (scaled > 0 && index > userIndex) {
            delta = WadRayMath.rayMul(scaled, index - userIndex);
            accruedRewards[user][asset] += delta;
        }
        userRewardIndex[user][asset] = index;
        emit Settled(user, asset, delta); // delta settled this call (not cumulative — indexer-safe)
    }

    function claim(address asset) external nonReentrant {
        _claim(msg.sender, asset);
    }

    /// @notice Pool-routed claim (StableRentPool.claimRewards). Never pause-blocked.
    function claimFor(address user, address asset) external onlyPool nonReentrant {
        _claim(user, asset);
    }

    function claimAll() external nonReentrant {
        for (uint256 i = 0; i < assets.length; i++) {
            address asset = assets[i];
            _settle(msg.sender, asset);
            uint256 amount = accruedRewards[msg.sender][asset];
            if (amount > 0) {
                _pay(msg.sender, asset, amount);
            }
        }
    }

    function _claim(address user, address asset) internal {
        _settle(user, asset);
        uint256 amount = accruedRewards[user][asset];
        if (amount == 0) revert NothingToClaim(user, asset);
        _pay(user, asset, amount);
    }

    function _pay(address user, address asset, uint256 amount) internal {
        uint256 balance = IERC20(rewardToken).balanceOf(address(this));
        if (balance == 0) revert RewardsExhausted(amount, balance);
        // Partial payment when the budget is nearly exhausted: pay what is available and keep
        // the residual accrued (audit M-3) — a late claimer is never permanently locked out.
        uint256 pay = amount < balance ? amount : balance;
        accruedRewards[user][asset] -= pay;
        SafeERC20.safeTransfer(IERC20(rewardToken), user, pay);
        emit RewardClaimed(user, asset, pay);
    }
}
