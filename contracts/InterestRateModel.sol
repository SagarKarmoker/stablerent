// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {WadRayMath} from "./libraries/WadRayMath.sol";

/// @notice Kinked utilisation interest model, per asset (doc 03 §2). All rates ray APR.
contract InterestRateModel is Ownable {
    error ZeroAddress();
    error InvalidParams();

    constructor() Ownable(msg.sender) {}
    using WadRayMath for uint256;

    struct Params {
        uint256 baseRate; // ray APR
        uint256 slope1; // ray APR at 100% utilisation below kink
        uint256 slope2; // ray APR slope above kink
        uint256 optimalUtilisation; // ray
        uint256 reserveFactor; // ray (10% = 0.1e27)
    }

    uint256 public constant MAX_BORROW_APR = 10 * WadRayMath.RAY; // 1000% sanity cap

    mapping(address => Params) public params;
    mapping(address => bool) public paramsConfigured;

    event RateParamsSet(
        address indexed asset,
        uint256 baseRate,
        uint256 slope1,
        uint256 slope2,
        uint256 optimalUtilisation,
        uint256 reserveFactor
    );

    function setParams(
        address asset,
        uint256 baseRate,
        uint256 slope1,
        uint256 slope2,
        uint256 optimalUtilisation,
        uint256 reserveFactor
    ) external onlyOwner {
        if (asset == address(0)) revert ZeroAddress();
        // Bounds (audit M-1/M-3): reserveFactor > RAY underflows supply-rate math and bricks the pool;
        // rates above the APR cap would overflow the curve additions before capping.
        if (reserveFactor > WadRayMath.RAY || optimalUtilisation > WadRayMath.RAY) revert InvalidParams();
        if (baseRate > MAX_BORROW_APR || slope1 > MAX_BORROW_APR || slope2 > MAX_BORROW_APR) revert InvalidParams();
        params[asset] = Params(baseRate, slope1, slope2, optimalUtilisation, reserveFactor);
        paramsConfigured[asset] = true;
        emit RateParamsSet(asset, baseRate, slope1, slope2, optimalUtilisation, reserveFactor);
    }

    function isConfigured(address asset) external view returns (bool) {
        return paramsConfigured[asset];
    }

    /// @notice Utilisation U = totalDebt / (availableLiquidity + totalDebt) [ray].
    function utilisation(address asset, uint256 totalDebt, uint256 availableLiquidity) public view returns (uint256) {
        return _utilisation(totalDebt, availableLiquidity);
    }

    function _utilisation(uint256 totalDebt, uint256 availableLiquidity) internal pure returns (uint256) {
        uint256 denom = availableLiquidity + totalDebt;
        if (denom == 0 || totalDebt == 0) return 0;
        return WadRayMath.rayDiv(totalDebt, denom);
    }

    function getRates(address asset, uint256 totalDebt, uint256 availableLiquidity)
        external
        view
        returns (uint256 liquidityRatePerSec, uint256 borrowRatePerSec)
    {
        Params storage p = params[asset];
        uint256 u = _utilisation(totalDebt, availableLiquidity);

        uint256 borrowAPR;
        if (u <= p.optimalUtilisation) {
            borrowAPR = p.baseRate + WadRayMath.rayMul(p.slope1, u);
        } else {
            borrowAPR = p.baseRate + WadRayMath.rayMul(p.slope1, p.optimalUtilisation)
                + WadRayMath.rayMul(p.slope2, u - p.optimalUtilisation);
        }
        if (borrowAPR > MAX_BORROW_APR) borrowAPR = MAX_BORROW_APR;

        uint256 supplyAPR = WadRayMath.rayMul(WadRayMath.rayMul(borrowAPR, u), WadRayMath.RAY - p.reserveFactor);

        return (WadRayMath.perSecondRate(supplyAPR), WadRayMath.perSecondRate(borrowAPR));
    }

    /// @notice Annual ray APRs — view helper for UI/tests.
    function getAPRs(address asset, uint256 totalDebt, uint256 availableLiquidity)
        external
        view
        returns (uint256 supplyAPR, uint256 borrowAPR)
    {
        Params storage p = params[asset];
        uint256 u = _utilisation(totalDebt, availableLiquidity);
        if (u <= p.optimalUtilisation) {
            borrowAPR = p.baseRate + WadRayMath.rayMul(p.slope1, u);
        } else {
            borrowAPR = p.baseRate + WadRayMath.rayMul(p.slope1, p.optimalUtilisation)
                + WadRayMath.rayMul(p.slope2, u - p.optimalUtilisation);
        }
        if (borrowAPR > MAX_BORROW_APR) borrowAPR = MAX_BORROW_APR;
        supplyAPR = WadRayMath.rayMul(WadRayMath.rayMul(borrowAPR, u), WadRayMath.RAY - p.reserveFactor);
    }
}
