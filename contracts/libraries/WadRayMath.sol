// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @notice Wad (1e18) and Ray (1e27) fixed-point helpers (Aave conventions, doc 03 §2/D-7).
library WadRayMath {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant RAY = 1e27;
    uint256 internal constant SECONDS_PER_YEAR = 365 days;

    error MathOverflow();

    function rayMul(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a * b) / RAY;
    }

    function rayDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a * RAY) / b;
    }

    function wadMul(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a * b) / WAD;
    }

    function wadDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a * WAD) / b;
    }

    /// @notice Linear per-second index accrual: index * (RAY + ratePerSec * dt) / RAY.
    function linearIndex(uint256 index, uint256 ratePerSecRay, uint256 dt) internal pure returns (uint256) {
        if (dt == 0 || ratePerSecRay == 0) return index;
        uint256 factor = RAY + ratePerSecRay * dt;
        return (index * factor) / RAY;
    }

    /// @notice Convert a ray APR into a per-second ray rate.
    function perSecondRate(uint256 aprRay) internal pure returns (uint256) {
        return aprRay / SECONDS_PER_YEAR;
    }

    function pow10(uint256 decimals) internal pure returns (uint256) {
        if (decimals == 0) return 1;
        uint256 result = 1;
        for (uint256 i = 0; i < decimals; i++) {
            result *= 10;
        }
        return result;
    }
}
