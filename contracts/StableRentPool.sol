// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {WadRayMath} from "./libraries/WadRayMath.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

interface IOracleAdapter {
    function getPrice(address asset) external view returns (uint256);
}

interface IInterestRateModel {
    function getRates(address asset, uint256 totalDebt, uint256 availableLiquidity)
        external
        view
        returns (uint256 liquidityRatePerSec, uint256 borrowRatePerSec);
    function isConfigured(address asset) external view returns (bool);
}

interface IDistributor {
    function settle(address user, address asset) external;
    function claimFor(address user, address asset) external;
    function pool() external view returns (address);
}

interface IScaledTokenUnderlying {
    function underlying() external view returns (address);
}

interface IScaledToken {
    function scaledBalanceOf(address user) external view returns (uint256);
    function totalScaledSupply() external view returns (uint256);
    function mintScaled(address user, uint256 scaledAmount) external;
    function burnScaled(address user, uint256 scaledAmount) external;
    function transferScaled(address from, address to, uint256 scaledAmount) external;
}

interface IWETH {
    function deposit() external payable;
    function withdraw(uint256 amount) external;
}

/// @notice StableRentPool core (doc 03 §1-5,8,9). Reserves: WBTC/WETH supply+collateral,
/// USDC/USDT borrow-only (seeded liquidity). Linear per-second ray indices, kinked rates.
/// Pause semantics (pinned, D-6): pause blocks supply/borrow; withdraw allowed only for
/// debt-free users; repay/liquidate/claim are never blocked. Per-reserve freeze blocks
/// new supply/borrow only.
contract StableRentPool is Ownable, ReentrancyGuard, Pausable {
    using WadRayMath for uint256;

    error AssetNotListed(address asset);
    error AssetAlreadyListed(address asset);
    error ZeroAmount();
    error PausedError();
    error InvalidRiskParams();
    error OnBehalfOfMismatch(address caller, address onBehalfOf);
    error DustAmount();
    error MaxReservesExceeded(uint256 length);
    error TokenAlreadyUsed(address token);
    error TokenUnderlyingMismatch(address asset, address token);
    error IrmNotConfigured(address asset);
    error DistributorMismatch(address distributor);
    error DirectEthNotAccepted();
    error NothingToSkim(address asset, uint256 balance, uint256 needed);
    error ZeroAddress();
    error ReserveFrozenError(address asset);
    error SupplyDisabled(address asset);
    error BorrowDisabled(address asset);
    error SupplyCapExceeded(address asset, uint256 cap, uint256 requestedTotal);
    error BorrowCapExceeded(address asset, uint256 cap, uint256 requestedTotal);
    error HealthFactorTooLow(uint256 healthFactor);
    error HealthFactorHealthy(address borrower, uint256 healthFactor);
    error InsufficientBorrowPower(uint256 availableBorrowsUSD, uint256 requiredUSD);
    error InsufficientLiquidity(address asset, uint256 available, uint256 required);
    error InsufficientBalance(address user, uint256 available, uint256 required);
    error NoDebt(address user, address asset);
    error SelfLiquidation();
    error SameAssetLiquidation();
    error CloseFactorExceeded(uint256 requested, uint256 maxClose);
    error ValueMismatch(uint256 sent, uint256 required);
    error NotWethReserve();
    error ETHTransferFailed(address to, uint256 amount);
    error DistributorNotSet();

    uint256 public constant CLOSE_FACTOR_WAD = 0.5e18; // 50%
    uint256 public constant HF_ONE = 1e18;

    struct RiskParams {
        uint256 ltv; // wad
        uint256 liquidationThreshold; // wad
        uint256 liquidationBonus; // wad (5% = 0.05e18)
        uint256 supplyCap; // underlying units, 0 = unlimited
        uint256 borrowCap; // underlying units, 0 = unlimited
        bool supplyEnabled;
        bool borrowEnabled;
    }

    struct Reserve {
        address underlying;
        address receiptToken;
        address debtToken;
        uint256 ltv;
        uint256 liquidationThreshold;
        uint256 liquidationBonus;
        uint256 supplyCap;
        uint256 borrowCap;
        bool supplyEnabled;
        bool borrowEnabled;
        bool frozen;
        bool listed;
        uint256 liquidityIndex;
        uint256 variableBorrowIndex;
        uint256 liquidityRate; // per-second ray (cached)
        uint256 variableBorrowRate; // per-second ray (cached)
        uint256 lastUpdateTimestamp;
    }

    struct ReserveData {
        address underlying;
        address receiptToken;
        address debtToken;
        uint256 ltv;
        uint256 liquidationThreshold;
        uint256 liquidationBonus;
        uint256 supplyCap;
        uint256 borrowCap;
        bool supplyEnabled;
        bool borrowEnabled;
        bool frozen;
        uint256 liquidityIndex;
        uint256 variableBorrowIndex;
        uint256 liquidityRate;
        uint256 variableBorrowRate;
        uint256 totalSupply;
        uint256 totalDebt;
        uint256 availableLiquidity;
    }

    IOracleAdapter public immutable oracle;
    IInterestRateModel public immutable interestRateModel;
    address public distributor;
    address public weth;

    address[] public reserveList;
    mapping(address => Reserve) private _reserves;

    event Supply(address indexed user, address indexed asset, uint256 amount, address indexed onBehalfOf);
    event Withdraw(address indexed user, address indexed asset, uint256 amount, address indexed onBehalfOf);
    event Borrow(address indexed user, address indexed asset, uint256 amount, address indexed onBehalfOf);
    event Repay(address indexed payer, address indexed user, address indexed asset, uint256 amount);
    event LiquidationCall(
        address indexed collateralAsset,
        address indexed debtAsset,
        address indexed borrower,
        uint256 debtCovered,
        uint256 collateralSeized,
        address liquidator
    );
    event ReserveAdded(address indexed asset, address receiptToken, address debtToken);
    event ReserveConfigured(
        address indexed asset,
        uint256 ltv,
        uint256 liquidationThreshold,
        uint256 liquidationBonus,
        uint256 supplyCap,
        uint256 borrowCap,
        bool supplyEnabled,
        bool borrowEnabled
    );
    event ReserveFrozen(address indexed asset, bool frozen);
    event LiquiditySeeded(address indexed asset, uint256 amount, address indexed from);
    event WethSet(address indexed weth);
    event SurplusSkimmed(address indexed asset, address indexed to, uint256 amount);
    event EthRescued(address indexed to, uint256 amount);
    event DistributorSet(address indexed distributor);

    constructor(address oracle_, address interestRateModel_, address distributor_, address weth_) Ownable(msg.sender) {
        if (oracle_ == address(0) || interestRateModel_ == address(0)) revert ZeroAddress();
        oracle = IOracleAdapter(oracle_);
        interestRateModel = IInterestRateModel(interestRateModel_);
        distributor = distributor_;
        weth = weth_;
    }

    // ---------- admin ----------

    function setDistributor(address distributor_) external onlyOwner {
        if (distributor_ == address(0)) revert ZeroAddress();
        if (IDistributor(distributor_).pool() != address(this)) revert DistributorMismatch(distributor_);
        distributor = distributor_;
        emit DistributorSet(distributor_);
    }

    function setWeth(address weth_) external onlyOwner {
        if (weth_ == address(0)) revert ZeroAddress();
        weth = weth_;
        emit WethSet(weth_);
    }

    function addReserve(address asset, address receiptToken_, address debtToken_, RiskParams calldata params)
        external
        onlyOwner
    {
        if (asset == address(0)) revert ZeroAddress();
        if (_reserves[asset].listed) revert AssetAlreadyListed(asset);
        if (receiptToken_ == address(0) || debtToken_ == address(0)) revert ZeroAddress();
        if (receiptToken_ == debtToken_ || receiptToken_ == asset || debtToken_ == asset) {
            revert TokenAlreadyUsed(receiptToken_);
        }
        if (IScaledTokenUnderlying(receiptToken_).underlying() != asset) {
            revert TokenUnderlyingMismatch(asset, receiptToken_);
        }
        if (IScaledTokenUnderlying(debtToken_).underlying() != asset) {
            revert TokenUnderlyingMismatch(asset, debtToken_);
        }
        if (reserveList.length >= 20) revert MaxReservesExceeded(reserveList.length);
        for (uint256 i = 0; i < reserveList.length; i++) {
            Reserve storage existing = _reserves[reserveList[i]];
            if (existing.receiptToken == receiptToken_ || existing.debtToken == debtToken_) {
                revert TokenAlreadyUsed(receiptToken_);
            }
        }
        if (params.borrowEnabled && !interestRateModel.isConfigured(asset)) revert IrmNotConfigured(asset);
        Reserve storage r = _reserves[asset];
        r.underlying = asset;
        r.receiptToken = receiptToken_;
        r.debtToken = debtToken_;
        _applyParams(r, params);
        r.listed = true;
        r.liquidityIndex = WadRayMath.RAY;
        r.variableBorrowIndex = WadRayMath.RAY;
        r.lastUpdateTimestamp = block.timestamp;
        reserveList.push(asset);
        emit ReserveAdded(asset, receiptToken_, debtToken_);
        emit ReserveConfigured(
            asset,
            params.ltv,
            params.liquidationThreshold,
            params.liquidationBonus,
            params.supplyCap,
            params.borrowCap,
            params.supplyEnabled,
            params.borrowEnabled
        );
    }

    function configureReserve(address asset, RiskParams calldata params) external onlyOwner {
        Reserve storage r = _listed(asset);
        _applyParams(r, params);
        emit ReserveConfigured(
            asset,
            params.ltv,
            params.liquidationThreshold,
            params.liquidationBonus,
            params.supplyCap,
            params.borrowCap,
            params.supplyEnabled,
            params.borrowEnabled
        );
    }

    function _applyParams(Reserve storage r, RiskParams calldata params) internal {
        // Bounds (audit M-3): ltv <= liquidationThreshold <= 100%, bonus <= 20%.
        if (params.ltv > params.liquidationThreshold || params.liquidationThreshold > WadRayMath.WAD) {
            revert InvalidRiskParams();
        }
        if (params.liquidationBonus > 0.2e18) revert InvalidRiskParams();
        r.ltv = params.ltv;
        r.liquidationThreshold = params.liquidationThreshold;
        r.liquidationBonus = params.liquidationBonus;
        r.supplyCap = params.supplyCap;
        r.borrowCap = params.borrowCap;
        r.supplyEnabled = params.supplyEnabled;
        r.borrowEnabled = params.borrowEnabled;
    }

    function setPaused(bool paused_) external onlyOwner {
        if (paused_ == paused()) return;
        if (paused_) _pause();
        else _unpause();
    }

    function freezeReserve(address asset, bool frozen) external onlyOwner {
        _listed(asset).frozen = frozen;
        emit ReserveFrozen(asset, frozen);
    }

    /// @notice Seed borrow-only liquidity (admin transfers tokens in). Emits LiquiditySeeded.
    function seedLiquidity(address asset, uint256 amount) external onlyOwner nonReentrant {
        _listed(asset);
        if (amount == 0) revert ZeroAmount();
        _updateReserve(asset);
        SafeERC20.safeTransferFrom(IERC20(asset), msg.sender, address(this), amount);
        _recomputeRates(asset);
        emit LiquiditySeeded(asset, amount, msg.sender);
    }

    // ---------- views ----------

    function reserveCount() external view returns (uint256) {
        return reserveList.length;
    }

    function isListed(address asset) external view returns (bool) {
        return _reserves[asset].listed;
    }

    function getReceiptToken(address asset) external view returns (address) {
        return _reserves[asset].receiptToken;
    }

    function getDebtToken(address asset) external view returns (address) {
        return _reserves[asset].debtToken;
    }

    function _listed(address asset) internal view returns (Reserve storage) {
        Reserve storage r = _reserves[asset];
        if (!r.listed) revert AssetNotListed(asset);
        return r;
    }

    function getLiquidityIndex(address asset) public view returns (uint256) {
        Reserve storage r = _reserves[asset];
        if (!r.listed) return WadRayMath.RAY;
        uint256 dt = block.timestamp - r.lastUpdateTimestamp;
        return WadRayMath.linearIndex(r.liquidityIndex, r.liquidityRate, dt);
    }

    function getVariableBorrowIndex(address asset) public view returns (uint256) {
        Reserve storage r = _reserves[asset];
        if (!r.listed) return WadRayMath.RAY;
        uint256 dt = block.timestamp - r.lastUpdateTimestamp;
        return WadRayMath.linearIndex(r.variableBorrowIndex, r.variableBorrowRate, dt);
    }

    function getReserveData(address asset) external view returns (ReserveData memory) {
        Reserve storage r = _listed(asset);
        return ReserveData({
            underlying: r.underlying,
            receiptToken: r.receiptToken,
            debtToken: r.debtToken,
            ltv: r.ltv,
            liquidationThreshold: r.liquidationThreshold,
            liquidationBonus: r.liquidationBonus,
            supplyCap: r.supplyCap,
            borrowCap: r.borrowCap,
            supplyEnabled: r.supplyEnabled,
            borrowEnabled: r.borrowEnabled,
            frozen: r.frozen,
            liquidityIndex: getLiquidityIndex(asset),
            variableBorrowIndex: getVariableBorrowIndex(asset),
            liquidityRate: r.liquidityRate,
            variableBorrowRate: r.variableBorrowRate,
            totalSupply: _totalSupply(asset),
            totalDebt: _totalDebt(asset),
            availableLiquidity: IERC20(asset).balanceOf(address(this))
        });
    }

    function getAccountData(address user)
        public
        view
        returns (uint256 totalCollateralUSD, uint256 totalDebtUSD, uint256 availableBorrowsUSD, uint256 healthFactor)
    {
        uint256 borrowPowerUSD;
        uint256 hfNumeratorUSD;
        bool hasScaledDebt;
        for (uint256 i = 0; i < reserveList.length; i++) {
            address asset = reserveList[i];
            Reserve storage r = _reserves[asset];
            uint256 supplyBal = _supplyBalanceOf(user, asset);
            if (supplyBal > 0) {
                uint256 valueUSD = _valueUSD(supplyBal, asset);
                totalCollateralUSD += valueUSD;
                borrowPowerUSD += WadRayMath.wadMul(valueUSD, r.ltv);
                hfNumeratorUSD += WadRayMath.wadMul(valueUSD, r.liquidationThreshold);
            }
            uint256 debtBal = _debtBalanceOf(user, asset);
            if (debtBal > 0) {
                hasScaledDebt = true;
                totalDebtUSD += _valueUSD(debtBal, asset, true); // debt rounds UP (conservative, audit L-3)
            }
        }
        availableBorrowsUSD = borrowPowerUSD > totalDebtUSD ? borrowPowerUSD - totalDebtUSD : 0;
        // HF is infinite only when scaled debt is truly zero — a debt flooring to $0 is not debt-free.
        healthFactor = !hasScaledDebt
            ? type(uint256).max
            : WadRayMath.wadDiv(hfNumeratorUSD, totalDebtUSD == 0 ? 1 : totalDebtUSD);
    }

    function _valueUSD(uint256 amount, address asset) internal view returns (uint256) {
        return _valueUSD(amount, asset, false);
    }

    function _valueUSD(uint256 amount, address asset, bool roundUp) internal view returns (uint256) {
        uint256 priceWad = oracle.getPrice(asset);
        uint256 denom = WadRayMath.pow10(IERC20Metadata(asset).decimals());
        return roundUp ? Math.mulDiv(amount, priceWad, denom, Math.Rounding.Ceil) : Math.mulDiv(amount, priceWad, denom);
    }

    function _supplyBalanceOf(address user, address asset) internal view returns (uint256) {
        address receipt = _reserves[asset].receiptToken;
        if (receipt == address(0)) return 0;
        return WadRayMath.rayMul(IScaledToken(receipt).scaledBalanceOf(user), getLiquidityIndex(asset));
    }

    function _debtBalanceOf(address user, address asset) internal view returns (uint256) {
        address debtToken = _reserves[asset].debtToken;
        if (debtToken == address(0)) return 0;
        return WadRayMath.rayMul(IScaledToken(debtToken).scaledBalanceOf(user), getVariableBorrowIndex(asset));
    }

    function _totalSupply(address asset) internal view returns (uint256) {
        address receipt = _reserves[asset].receiptToken;
        if (receipt == address(0)) return 0;
        return WadRayMath.rayMul(IScaledToken(receipt).totalScaledSupply(), getLiquidityIndex(asset));
    }

    function _totalDebt(address asset) internal view returns (uint256) {
        address debtToken = _reserves[asset].debtToken;
        if (debtToken == address(0)) return 0;
        return WadRayMath.rayMul(IScaledToken(debtToken).totalScaledSupply(), getVariableBorrowIndex(asset));
    }

    function _userHasDebt(address user) internal view returns (bool) {
        for (uint256 i = 0; i < reserveList.length; i++) {
            address debtToken = _reserves[reserveList[i]].debtToken;
            if (debtToken != address(0) && IScaledToken(debtToken).scaledBalanceOf(user) > 0) return true;
        }
        return false;
    }

    // ---------- reserve accrual ----------

    function updateReserve(address asset) external {
        _updateReserve(asset);
    }

    function _updateReserve(address asset) internal {
        Reserve storage r = _listed(asset);
        uint256 dt = block.timestamp - r.lastUpdateTimestamp;
        if (dt > 0) {
            r.liquidityIndex = WadRayMath.linearIndex(r.liquidityIndex, r.liquidityRate, dt);
            r.variableBorrowIndex = WadRayMath.linearIndex(r.variableBorrowIndex, r.variableBorrowRate, dt);
            r.lastUpdateTimestamp = block.timestamp;
        }
        _recomputeRates(asset);
    }

    function _recomputeRates(address asset) internal {
        Reserve storage r = _reserves[asset];
        uint256 totalDebt = WadRayMath.rayMul(
            r.debtToken == address(0) ? 0 : IScaledToken(r.debtToken).totalScaledSupply(), r.variableBorrowIndex
        );
        uint256 available = IERC20(asset).balanceOf(address(this));
        (uint256 liquidityRate, uint256 borrowRate) = interestRateModel.getRates(asset, totalDebt, available);
        r.liquidityRate = liquidityRate;
        r.variableBorrowRate = borrowRate;
    }

    function _settleRewards(address user, address asset) internal {
        if (distributor != address(0)) {
            IDistributor(distributor).settle(user, asset);
        }
    }

    // ---------- supply ----------

    function supply(address asset, uint256 amount, address onBehalfOf) external nonReentrant {
        Reserve storage r = _listed(asset);
        if (amount == 0) revert ZeroAmount();
        if (onBehalfOf == address(0)) revert ZeroAddress();
        if (paused()) revert PausedError();
        if (r.frozen) revert ReserveFrozenError(asset);
        if (!r.supplyEnabled) revert SupplyDisabled(asset);
        _updateReserve(asset);
        if (r.supplyCap != 0) {
            uint256 totalAfter = _totalSupply(asset) + amount;
            if (totalAfter > r.supplyCap) revert SupplyCapExceeded(asset, r.supplyCap, totalAfter);
        }
        _settleRewards(onBehalfOf, asset);
        uint256 scaled = WadRayMath.rayDiv(amount, r.liquidityIndex);
        if (scaled == 0) revert DustAmount();
        IScaledToken(r.receiptToken).mintScaled(onBehalfOf, scaled);
        SafeERC20.safeTransferFrom(IERC20(asset), msg.sender, address(this), amount);
        _recomputeRates(asset);
        emit Supply(msg.sender, asset, amount, onBehalfOf);
    }

    function depositETH(uint256 amount, address onBehalfOf) external payable nonReentrant {
        if (amount == 0) revert ZeroAmount();
        if (msg.value != amount) revert ValueMismatch(msg.value, amount);
        if (onBehalfOf == address(0)) revert ZeroAddress();
        if (weth == address(0)) revert NotWethReserve();
        Reserve storage r = _reserves[weth];
        if (!r.listed) revert NotWethReserve();
        if (paused()) revert PausedError();
        if (r.frozen) revert ReserveFrozenError(weth);
        if (!r.supplyEnabled) revert SupplyDisabled(weth);
        _updateReserve(weth);
        if (r.supplyCap != 0) {
            uint256 totalAfter = _totalSupply(weth) + amount;
            if (totalAfter > r.supplyCap) revert SupplyCapExceeded(weth, r.supplyCap, totalAfter);
        }
        _settleRewards(onBehalfOf, weth);
        uint256 scaled = WadRayMath.rayDiv(amount, r.liquidityIndex);
        if (scaled == 0) revert DustAmount();
        IScaledToken(r.receiptToken).mintScaled(onBehalfOf, scaled);
        IWETH(weth).deposit{value: amount}();
        _recomputeRates(weth);
        emit Supply(msg.sender, weth, amount, onBehalfOf);
    }

    // ---------- borrow / repay ----------

    function borrow(address asset, uint256 amount, address onBehalfOf) external nonReentrant {
        Reserve storage r = _listed(asset);
        if (amount == 0) revert ZeroAmount();
        if (onBehalfOf == address(0)) revert ZeroAddress();
        if (msg.sender != onBehalfOf) revert OnBehalfOfMismatch(msg.sender, onBehalfOf); // consent (audit H-1)
        if (paused()) revert PausedError();
        if (r.frozen) revert ReserveFrozenError(asset);
        if (!r.borrowEnabled) revert BorrowDisabled(asset);
        _updateReserve(asset);
        uint256 available = IERC20(asset).balanceOf(address(this));
        if (amount > available) revert InsufficientLiquidity(asset, available, amount);
        if (r.borrowCap != 0) {
            uint256 totalAfter = _totalDebt(asset) + amount;
            if (totalAfter > r.borrowCap) revert BorrowCapExceeded(asset, r.borrowCap, totalAfter);
        }
        (,, uint256 availableBorrowsUSD,) = getAccountData(onBehalfOf);
        uint256 requiredUSD = _valueUSD(amount, asset);
        if (requiredUSD > availableBorrowsUSD) {
            revert InsufficientBorrowPower(availableBorrowsUSD, requiredUSD);
        }
        uint256 scaled = WadRayMath.rayDiv(amount, r.variableBorrowIndex);
        if (scaled == 0) revert DustAmount();
        IScaledToken(r.debtToken).mintScaled(onBehalfOf, scaled);
        SafeERC20.safeTransfer(IERC20(asset), onBehalfOf, amount);
        (,,, uint256 hf) = getAccountData(onBehalfOf);
        if (hf < HF_ONE) revert HealthFactorTooLow(hf);
        _recomputeRates(asset);
        emit Borrow(msg.sender, asset, amount, onBehalfOf);
    }

    function repay(address asset, uint256 amount, address onBehalfOf) external nonReentrant returns (uint256 paid) {
        Reserve storage r = _listed(asset);
        if (amount == 0) revert ZeroAmount();
        if (onBehalfOf == address(0)) revert ZeroAddress();
        _updateReserve(asset);
        uint256 scaledDebt = IScaledToken(r.debtToken).scaledBalanceOf(onBehalfOf);
        if (scaledDebt == 0) revert NoDebt(onBehalfOf, asset);
        uint256 debtBal = WadRayMath.rayMul(scaledDebt, r.variableBorrowIndex);
        paid = amount == type(uint256).max ? debtBal : (amount < debtBal ? amount : debtBal);
        if (paid == 0) revert ZeroAmount();
        uint256 burnScaled = paid == debtBal ? scaledDebt : WadRayMath.rayDiv(paid, r.variableBorrowIndex);
        if (burnScaled == 0) burnScaled = 1;
        if (burnScaled > scaledDebt) burnScaled = scaledDebt;
        IScaledToken(r.debtToken).burnScaled(onBehalfOf, burnScaled);
        SafeERC20.safeTransferFrom(IERC20(asset), msg.sender, address(this), paid);
        _recomputeRates(asset);
        emit Repay(msg.sender, onBehalfOf, asset, paid);
    }

    // ---------- withdraw ----------

    function withdraw(address asset, uint256 amount, address onBehalfOf) external nonReentrant returns (uint256 sent) {
        _listed(asset);
        if (amount == 0) revert ZeroAmount();
        if (onBehalfOf == address(0)) revert ZeroAddress();
        if (msg.sender != onBehalfOf) revert OnBehalfOfMismatch(msg.sender, onBehalfOf); // consent (audit H-1)
        if (paused() && _userHasDebt(onBehalfOf)) revert PausedError();
        sent = _withdraw(asset, amount, onBehalfOf);
        SafeERC20.safeTransfer(IERC20(asset), onBehalfOf, sent);
        _recomputeRates(asset); // after tokens leave (audit L-2)
        emit Withdraw(msg.sender, asset, sent, onBehalfOf);
    }

    function withdrawETH(uint256 amount, address onBehalfOf) external nonReentrant returns (uint256 sent) {
        if (amount == 0) revert ZeroAmount();
        if (onBehalfOf == address(0)) revert ZeroAddress();
        if (msg.sender != onBehalfOf) revert OnBehalfOfMismatch(msg.sender, onBehalfOf); // consent (audit H-1)
        if (weth == address(0)) revert NotWethReserve();
        if (!_reserves[weth].listed) revert NotWethReserve();
        if (paused() && _userHasDebt(onBehalfOf)) revert PausedError();
        sent = _withdraw(weth, amount, onBehalfOf);
        IWETH(weth).withdraw(sent);
        (bool ok,) = onBehalfOf.call{value: sent}("");
        if (!ok) revert ETHTransferFailed(onBehalfOf, sent);
        _recomputeRates(weth); // after tokens leave (audit L-2)
        emit Withdraw(msg.sender, weth, sent, onBehalfOf);
    }

    function _withdraw(address asset, uint256 amount, address onBehalfOf) internal returns (uint256 sent) {
        Reserve storage r = _reserves[asset];
        _updateReserve(asset);
        _settleRewards(onBehalfOf, asset);
        uint256 scaledBal = IScaledToken(r.receiptToken).scaledBalanceOf(onBehalfOf);
        if (scaledBal == 0) revert InsufficientBalance(onBehalfOf, 0, amount);
        uint256 balance = WadRayMath.rayMul(scaledBal, r.liquidityIndex);
        uint256 burnScaled;
        if (amount == type(uint256).max) {
            burnScaled = scaledBal;
            sent = balance;
        } else {
            if (amount > balance) revert InsufficientBalance(onBehalfOf, balance, amount);
            sent = amount;
            burnScaled = WadRayMath.rayDiv(amount, r.liquidityIndex);
            if (burnScaled == 0) burnScaled = 1;
            if (burnScaled > scaledBal) burnScaled = scaledBal;
        }
        IScaledToken(r.receiptToken).burnScaled(onBehalfOf, burnScaled);
        if (_userHasDebt(onBehalfOf)) {
            (,,, uint256 hf) = getAccountData(onBehalfOf);
            if (hf < HF_ONE) revert HealthFactorTooLow(hf);
        }
        // NOTE: rates are recomputed by withdraw/withdrawETH AFTER the outer token transfer (audit L-2).
    }

    // ---------- liquidation ----------

    function liquidateCall(address collateralAsset, address debtAsset, uint256 debtToCover, address borrower)
        external
        nonReentrant
    {
        if (collateralAsset == debtAsset) revert SameAssetLiquidation();
        Reserve storage collR = _listed(collateralAsset);
        Reserve storage debtR = _listed(debtAsset);
        if (borrower == address(0)) revert ZeroAddress();
        if (borrower == msg.sender) revert SelfLiquidation();

        _updateReserve(collateralAsset);
        if (collateralAsset != debtAsset) _updateReserve(debtAsset);

        (, uint256 debtUSD,, uint256 hf) = getAccountData(borrower);
        if (debtUSD == 0) revert NoDebt(borrower, debtAsset);
        if (hf >= HF_ONE) revert HealthFactorHealthy(borrower, hf);

        uint256 scaledDebt = IScaledToken(debtR.debtToken).scaledBalanceOf(borrower);
        uint256 debtBal = WadRayMath.rayMul(scaledDebt, debtR.variableBorrowIndex);
        uint256 maxClose = (debtBal * CLOSE_FACTOR_WAD) / WadRayMath.WAD;
        uint256 debtCovered = debtToCover == type(uint256).max ? maxClose : debtToCover;
        if (debtCovered == 0) revert ZeroAmount();
        if (debtCovered > maxClose) revert CloseFactorExceeded(debtCovered, maxClose);

        uint256 priceDebt = oracle.getPrice(debtAsset);
        uint256 priceColl = oracle.getPrice(collateralAsset);
        uint8 decDebt = IERC20Metadata(debtAsset).decimals();
        uint8 decColl = IERC20Metadata(collateralAsset).decimals();

        uint256 seized = _seizedForDebt(debtCovered, priceDebt, priceColl, decDebt, decColl, collR.liquidationBonus);

        uint256 scaledColl = IScaledToken(collR.receiptToken).scaledBalanceOf(borrower);
        uint256 collBal = WadRayMath.rayMul(scaledColl, collR.liquidityIndex);
        if (seized > collBal) {
            seized = collBal;
            uint256 collValueUSD = Math.mulDiv(seized, priceColl, WadRayMath.pow10(decColl));
            uint256 coveredUSD = Math.mulDiv(collValueUSD, WadRayMath.WAD, WadRayMath.WAD + collR.liquidationBonus);
            debtCovered = Math.mulDiv(coveredUSD, WadRayMath.pow10(decDebt), priceDebt);
            if (debtCovered > maxClose) {
                debtCovered = maxClose;
                // Recompute seized for the clamped payment so seizure always matches debt paid (audit L-4).
                seized = _seizedForDebt(debtCovered, priceDebt, priceColl, decDebt, decColl, collR.liquidationBonus);
                if (seized > collBal) seized = collBal;
            }
        }
        if (seized == 0 || debtCovered == 0) revert ZeroAmount();

        _settleRewards(borrower, collateralAsset);
        _settleRewards(msg.sender, collateralAsset);

        uint256 burnCollScaled = seized == collBal ? scaledColl : WadRayMath.rayDiv(seized, collR.liquidityIndex);
        if (burnCollScaled == 0) burnCollScaled = 1;
        if (burnCollScaled > scaledColl) {
            burnCollScaled = scaledColl;
            seized = WadRayMath.rayMul(burnCollScaled, collR.liquidityIndex);
        }
        uint256 burnDebtScaled =
            debtCovered == debtBal ? scaledDebt : WadRayMath.rayDiv(debtCovered, debtR.variableBorrowIndex);
        if (burnDebtScaled == 0) burnDebtScaled = 1;
        if (burnDebtScaled > scaledDebt) burnDebtScaled = scaledDebt;

        IScaledToken(debtR.debtToken).burnScaled(borrower, burnDebtScaled);
        IScaledToken(collR.receiptToken).transferScaled(borrower, msg.sender, burnCollScaled);
        SafeERC20.safeTransferFrom(IERC20(debtAsset), msg.sender, address(this), debtCovered);

        _recomputeRates(collateralAsset);
        _recomputeRates(debtAsset);
        emit LiquidationCall(collateralAsset, debtAsset, borrower, debtCovered, seized, msg.sender);
    }

    // ---------- rewards ----------

    function _seizedForDebt(
        uint256 debtCovered_,
        uint256 priceDebt_,
        uint256 priceColl_,
        uint8 decDebt_,
        uint8 decColl_,
        uint256 bonus_
    ) internal pure returns (uint256) {
        uint256 debtValueUSD = Math.mulDiv(debtCovered_, priceDebt_, WadRayMath.pow10(decDebt_));
        uint256 seizedWithBonusUSD = WadRayMath.wadMul(debtValueUSD, WadRayMath.WAD + bonus_);
        return Math.mulDiv(seizedWithBonusUSD, WadRayMath.pow10(decColl_), priceColl_);
    }

    /// @notice Sweep surplus cash above net user claims to `to` (owner-only; audit M-2).
    /// Surplus = pool token balance − max(supplyClaims − debtClaims, 0), so user claims
    /// can never be skimmed. Recovers donations and the reserve-factor spread.
    function skimSurplus(address asset, address to) external onlyOwner nonReentrant {
        _listed(asset);
        if (to == address(0)) revert ZeroAddress();
        _updateReserve(asset);
        uint256 supplyClaim = _totalSupply(asset);
        uint256 debtClaim = _totalDebt(asset);
        uint256 needed = supplyClaim > debtClaim ? supplyClaim - debtClaim : 0;
        uint256 balance = IERC20(asset).balanceOf(address(this));
        if (balance <= needed) revert NothingToSkim(asset, balance, needed);
        uint256 surplus = balance - needed;
        SafeERC20.safeTransfer(IERC20(asset), to, surplus);
        emit SurplusSkimmed(asset, to, surplus);
    }

    /// @notice Rescue ETH stranded by direct sends / selfdestruct (owner-only; audit C-10).
    /// At rest the pool should hold no ETH (withdrawETH unwraps within the same tx).
    function rescueETH(address to) external onlyOwner nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        uint256 amount = address(this).balance;
        if (amount == 0) revert ZeroAmount();
        (bool ok,) = to.call{value: amount}("");
        if (!ok) revert ETHTransferFailed(to, amount);
        emit EthRescued(to, amount);
    }

    function claimRewards(address asset) external nonReentrant {
        if (distributor == address(0)) revert DistributorNotSet();
        IDistributor(distributor).claimFor(msg.sender, asset);
    }

    receive() external payable {
        // Only the WETH contract may send ETH here (withdraw callback). Direct sends are
        // rejected instead of being silently trapped; rescueETH recovers any forced ETH.
        if (msg.sender != weth) revert DirectEthNotAccepted();
    }
}
