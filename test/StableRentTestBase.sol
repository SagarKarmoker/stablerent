// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {StableRentPool} from "../contracts/StableRentPool.sol";
import {OracleAdapter} from "../contracts/OracleAdapter.sol";
import {InterestRateModel} from "../contracts/InterestRateModel.sol";
import {RewardDistributor} from "../contracts/RewardDistributor.sol";
import {SrentToken} from "../contracts/tokens/SrentToken.sol";
import {ReceiptToken} from "../contracts/tokens/ReceiptToken.sol";
import {DebtToken} from "../contracts/tokens/DebtToken.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockERC20} from "../contracts/tokens/mocks/MockERC20.sol";
import {MockWETH} from "../contracts/mocks/MockWETH.sol";
import {MockNoReturnERC20, INoReturnERC20} from "../contracts/mocks/MockNoReturnERC20.sol";
import {MockPriceFeed} from "../contracts/mocks/MockPriceFeed.sol";

abstract contract StableRentTestBase is Test {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant RAY = 1e27;
    uint256 internal constant YEAR = 365 days;

    StableRentPool pool;
    OracleAdapter oracle;
    InterestRateModel irm;
    RewardDistributor distributor;
    SrentToken srent;

    MockERC20 wbtc;
    MockWETH weth;
    MockERC20 usdc;
    MockNoReturnERC20 usdt; // USDT-style no-return token

    MockPriceFeed wbtcFeed;
    MockPriceFeed ethFeed;
    MockPriceFeed usdcFeed;
    MockPriceFeed usdtFeed;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address liquidator = makeAddr("liquidator");

    function setUp() public virtual {
        vm.warp(1_000_000);

        oracle = new OracleAdapter();
        irm = new InterestRateModel();
        distributor = new RewardDistributor(address(0), address(0));
        srent = new SrentToken(address(distributor), address(this), 80_000_000e18, 20_000_000e18);
        distributor.setRewardToken(address(srent));

        wbtc = new MockERC20("Mock WBTC", "WBTC", 8);
        weth = new MockWETH();
        usdc = new MockERC20("Mock USDC", "USDC", 6);
        usdt = new MockNoReturnERC20("Mock USDT", "USDT", 6);

        wbtcFeed = new MockPriceFeed(8, 65_000e8);
        ethFeed = new MockPriceFeed(8, 3_000e8);
        usdcFeed = new MockPriceFeed(8, 1e8);
        usdtFeed = new MockPriceFeed(8, 1e8);
        oracle.setFeed(address(wbtc), address(wbtcFeed));
        oracle.setFeed(address(weth), address(ethFeed));
        oracle.setFeed(address(usdc), address(usdcFeed));
        oracle.setFeed(address(usdt), address(usdtFeed));
        oracle.setHeartbeat(address(wbtc), 1 hours);
        oracle.setHeartbeat(address(weth), 1 hours);
        oracle.setHeartbeat(address(usdc), 24 hours);
        oracle.setHeartbeat(address(usdt), 24 hours);

        irm.setParams(address(wbtc), 0, 0.1e27, 1e27, 0.8e27, 0.1e27);
        irm.setParams(address(weth), 0, 0.1e27, 1e27, 0.8e27, 0.1e27);
        irm.setParams(address(usdc), 0.02e27, 0.08e27, 1e27, 0.9e27, 0.1e27);
        irm.setParams(address(usdt), 0.02e27, 0.08e27, 1e27, 0.9e27, 0.1e27);

        pool = new StableRentPool(address(oracle), address(irm), address(distributor), address(weth));
        distributor.setPool(address(pool));

        _addReserve(
            address(wbtc),
            "WBTC",
            8,
            StableRentPool.RiskParams(0.7e18, 0.75e18, 0.05e18, 10_000e8, 0, true, false),
            true
        );
        _addReserve(
            address(weth),
            "WETH",
            18,
            StableRentPool.RiskParams(0.75e18, 0.8e18, 0.05e18, 1_000_000e18, 0, true, false),
            true
        );
        _addReserve(address(usdc), "USDC", 6, StableRentPool.RiskParams(0, 0, 0, 0, 1_000_000e6, false, true), false);
        _addReserve(address(usdt), "USDT", 6, StableRentPool.RiskParams(0, 0, 0, 0, 1_000_000e6, false, true), false);

        // Seed borrow liquidity.
        usdc.mint(address(this), 1_000_000e6);
        usdc.approve(address(pool), type(uint256).max);
        pool.seedLiquidity(address(usdc), 1_000_000e6);
        usdt.mint(address(this), 1_000_000e6);
        INoReturnERC20(address(usdt)).approve(address(pool), type(uint256).max);
        pool.seedLiquidity(address(usdt), 1_000_000e6);
    }

    function _addReserve(
        address asset,
        string memory baseSymbol,
        uint8 dec,
        StableRentPool.RiskParams memory params,
        bool earnRewards
    ) internal {
        ReceiptToken receipt = new ReceiptToken(
            string.concat("StableRent ", baseSymbol), string.concat("a", baseSymbol), asset, dec
        );
        DebtToken debt =
            new DebtToken(string.concat("Variable Debt ", baseSymbol), string.concat("d", baseSymbol), asset, dec);
        receipt.setPool(address(pool));
        debt.setPool(address(pool));
        pool.addReserve(asset, address(receipt), address(debt), params);
        if (earnRewards) distributor.registerAsset(asset, address(receipt));
    }

    // --- user helpers ---

    function _supplyWETH(address user, uint256 amountEth) internal {
        vm.deal(user, amountEth);
        vm.startPrank(user);
        weth.deposit{value: amountEth}();
        weth.approve(address(pool), type(uint256).max);
        pool.supply(address(weth), amountEth, user);
        vm.stopPrank();
    }

    function _supplyWBTC(address user, uint256 amount) internal {
        wbtc.mint(user, amount);
        vm.startPrank(user);
        wbtc.approve(address(pool), type(uint256).max);
        pool.supply(address(wbtc), amount, user);
        vm.stopPrank();
    }

    function _mintUsdc(address user, uint256 amount) internal {
        usdc.mint(user, amount);
        vm.prank(user);
        usdc.approve(address(pool), type(uint256).max);
    }

    function _mintUsdt(address user, uint256 amount) internal {
        usdt.mint(user, amount);
        vm.prank(user);
        INoReturnERC20(address(usdt)).approve(address(pool), type(uint256).max);
    }

    function _receipt(address asset) internal view returns (IERC20) {
        return IERC20(pool.getReceiptToken(asset));
    }

    function _debtToken(address asset) internal view returns (IERC20) {
        return IERC20(pool.getDebtToken(asset));
    }

    function _assertApprox(uint256 actual, uint256 expected, uint256 tol, string memory what) internal pure {
        uint256 diff = actual > expected ? actual - expected : expected - actual;
        require(diff <= tol, string.concat("approx failed: ", what));
    }
}
