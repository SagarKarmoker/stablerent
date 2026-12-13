// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/// @notice Wad (1e18) and Ray (1e27) fixed-point helpers (Aave conventions, doc 03 §2/D-7).
/// Arithmetic is delegated to OpenZeppelin Math.mulDiv (512-bit intermediate, overflow-safe);
/// this library only pins the wad/ray scales and the linear-index convention.
library WadRayMath {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant RAY = 1e27;
    uint256 internal constant SECONDS_PER_YEAR = 365 days;

    function rayMul(uint256 a, uint256 b) internal pure returns (uint256) {
        return Math.mulDiv(a, b, RAY);
    }

    function rayDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        return Math.mulDiv(a, RAY, b);
    }

    function wadMul(uint256 a, uint256 b) internal pure returns (uint256) {
        return Math.mulDiv(a, b, WAD);
    }

    function wadDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        return Math.mulDiv(a, WAD, b);
    }

    /// @notice Linear per-second index accrual: index * (RAY + ratePerSec * dt) / RAY.
    /// Accepted Aave-style property (audit M-1): materialising the index more frequently
    /// compounds within intervals (cross term r^2*dt1*dt2). Projection and materialisation
    /// use this same formula, so views always match a poke right now; the drift vs a single
    /// year-long linear step is bounded by interaction frequency and accepted for testnet.
    function linearIndex(uint256 index, uint256 ratePerSecRay, uint256 dt) internal pure returns (uint256) {
        if (dt == 0 || ratePerSecRay == 0) return index;
        uint256 factor = RAY + Math.mulDiv(ratePerSecRay, dt, 1);
        return Math.mulDiv(index, factor, RAY);
    }

    /// @notice Convert a ray APR into a per-second ray rate.
    function perSecondRate(uint256 aprRay) internal pure returns (uint256) {
        return aprRay / SECONDS_PER_YEAR;
    }

    function pow10(uint256 decimals) internal pure returns (uint256) {
        return 10 ** decimals;
    }
}
