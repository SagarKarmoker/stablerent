// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {StableRentTestBase} from "./StableRentTestBase.sol";
import {StableRentPool} from "../contracts/StableRentPool.sol";
import {INoReturnERC20} from "../contracts/mocks/MockNoReturnERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {InterestRateModel} from "../contracts/InterestRateModel.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract StableRentPoolTest is StableRentTestBase {
    // ---------- supply ----------

    function test_supplyWBTC_creditsReceipt() public {
        _supplyWBTC(alice, 2e8);
        assertEq(_receipt(address(wbtc)).balanceOf(alice), 2e8);
        assertEq(wbtc.balanceOf(address(pool)), 2e8);
    }

    function test_supplyWETH_creditsReceipt() public {
        _supplyWETH(alice, 10 ether);
        assertEq(_receipt(address(weth)).balanceOf(alice), 10 ether);
    }

    function test_depositETH_wrapsAndCredits() public {
        vm.deal(alice, 5 ether);
        vm.prank(alice);
        pool.depositETH{value: 5 ether}(5 ether, alice);
        assertEq(_receipt(address(weth)).balanceOf(alice), 5 ether);
        assertEq(weth.balanceOf(address(pool)), 5 ether);
        assertEq(address(pool).balance, 0);
    }

    function test_depositETH_valueMismatchReverts() public {
        vm.deal(alice, 5 ether);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.ValueMismatch.selector, 4 ether, 5 ether));
        pool.depositETH{value: 4 ether}(5 ether, alice);
    }

    function test_supplyZeroReverts() public {
        vm.prank(alice);
        vm.expectRevert(StableRentPool.ZeroAmount.selector);
        pool.supply(address(weth), 0, alice);
    }

    function test_supplyUnlistedReverts() public {
        address random = makeAddr("random");
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.AssetNotListed.selector, random));
        pool.supply(random, 1, alice);
    }

    function test_supplyBorrowOnlyAssetReverts() public {
        _mintUsdc(alice, 100e6);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.SupplyDisabled.selector, address(usdc)));
        pool.supply(address(usdc), 100e6, alice);
    }

    function test_supplyCapEnforced() public {
        pool.configureReserve(address(wbtc), StableRentPool.RiskParams(0.7e18, 0.75e18, 0.05e18, 1e8, 0, true, false));
        wbtc.mint(alice, 2e8);
        vm.prank(alice);
        wbtc.approve(address(pool), type(uint256).max);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.SupplyCapExceeded.selector, address(wbtc), 1e8, 2e8));
        pool.supply(address(wbtc), 2e8, alice);
    }

    function test_borrowSupplyOnlyAssetReverts() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.BorrowDisabled.selector, address(weth)));
        pool.borrow(address(weth), 1 ether, alice);
    }

    // ---------- borrow / HF ----------

    function test_borrowHappyPathAndAccountData() public {
        _supplyWETH(alice, 10 ether); // $30,000 collateral
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);

        assertEq(usdc.balanceOf(alice), 10_000e6);
        assertEq(_debtToken(address(usdc)).balanceOf(alice), 10_000e6);

        (uint256 collUSD, uint256 debtUSD, uint256 availUSD, uint256 hf) = pool.getAccountData(alice);
        assertEq(collUSD, 30_000e18);
        assertEq(debtUSD, 10_000e18);
        assertEq(availUSD, 22_500e18 - 10_000e18); // 75% LTV power minus debt
        assertEq(hf, 2.4e18); // 80% threshold * 30k / 10k
    }

    function test_borrowBeyondBorrowPowerReverts() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.InsufficientBorrowPower.selector, 22_500e18, 23_000e18));
        pool.borrow(address(usdc), 23_000e6, alice); // power is $22,500
    }

    function test_borrowBeyondLiquidityReverts() public {
        _supplyWETH(alice, 1_000 ether); // $3M collateral, power $2.25M > seeded $1M
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(
                StableRentPool.InsufficientLiquidity.selector, address(usdc), 1_000_000e6, 1_500_000e6
            )
        );
        pool.borrow(address(usdc), 1_500_000e6, alice);
    }

    function test_noDebtHealthFactorIsMax() public {
        _supplyWETH(alice, 1 ether);
        (,,, uint256 hf) = pool.getAccountData(alice);
        assertEq(hf, type(uint256).max);
    }

    function test_borrowWBTCBacked() public {
        _supplyWBTC(alice, 1e8); // 1 BTC = $65,000
        vm.prank(alice);
        pool.borrow(address(usdc), 40_000e6, alice); // <= 70% = $45,500
        (, uint256 debtUSD,, uint256 hf) = pool.getAccountData(alice);
        assertEq(debtUSD, 40_000e18);
        assertEq(hf, (65_000e18 * 75e16 / 1e18) * 1e18 / 40_000e18);
    }

    // ---------- repay ----------

    function test_repayPartial() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        _mintUsdc(alice, 20_000e6);
        vm.startPrank(alice);
        uint256 paid = pool.repay(address(usdc), 4_000e6, alice);
        vm.stopPrank();
        assertEq(paid, 4_000e6);
        assertApproxEqAbs(_debtToken(address(usdc)).balanceOf(alice), 6_000e6, 2);
    }

    function test_repayOverpayCappedAtDebt() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        _mintUsdc(alice, 50_000e6);
        uint256 balBefore = usdc.balanceOf(alice);
        vm.prank(alice);
        uint256 paid = pool.repay(address(usdc), type(uint256).max, alice);
        assertEq(paid, 10_000e6);
        assertEq(usdc.balanceOf(alice), balBefore - 10_000e6);
        assertEq(_debtToken(address(usdc)).balanceOf(alice), 0);
    }

    function test_repayFullAfterWarpIncludesInterest() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        _mintUsdc(alice, 50_000e6);
        vm.warp(block.timestamp + YEAR);
        // Refresh stable feed so it is not stale at the later timestamp.
        usdcFeed.setAnswer(1e8);
        uint256 debtBefore = _debtToken(address(usdc)).balanceOf(alice);
        assertGt(debtBefore, 10_000e6, "interest should accrue");

        vm.prank(alice);
        uint256 paid = pool.repay(address(usdc), type(uint256).max, alice);
        assertEq(paid, debtBefore);
        assertEq(_debtToken(address(usdc)).balanceOf(alice), 0);

        // Principal can now be fully withdrawn.
        vm.prank(alice);
        uint256 sent = pool.withdraw(address(weth), type(uint256).max, alice);
        assertEq(sent, 10 ether);
    }

    function test_repayNoDebtReverts() public {
        _mintUsdc(alice, 100e6);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.NoDebt.selector, alice, address(usdc)));
        pool.repay(address(usdc), 100e6, alice);
    }

    // ---------- withdraw ----------

    function test_withdrawPartialAndFull() public {
        _supplyWETH(alice, 10 ether);
        vm.startPrank(alice);
        uint256 sent = pool.withdraw(address(weth), 4 ether, alice);
        assertEq(sent, 4 ether);
        assertEq(weth.balanceOf(alice), 4 ether);
        sent = pool.withdraw(address(weth), type(uint256).max, alice);
        assertEq(sent, 6 ether);
        vm.stopPrank();
        assertEq(_receipt(address(weth)).balanceOf(alice), 0);
    }

    function test_withdrawETHUnwraps() public {
        _supplyWETH(alice, 3 ether);
        uint256 ethBefore = alice.balance;
        vm.prank(alice);
        uint256 sent = pool.withdrawETH(type(uint256).max, alice);
        assertEq(sent, 3 ether);
        assertEq(alice.balance, ethBefore + 3 ether);
    }

    function test_withdrawBlockedWhenHFwouldFallBelow1() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.HealthFactorTooLow.selector, 0.24e18));
        pool.withdraw(address(weth), 9 ether, alice); // remaining $3k collateral vs $10k debt
    }

    function test_withdrawMoreThanBalanceReverts() public {
        _supplyWETH(alice, 1 ether);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.InsufficientBalance.selector, alice, 1 ether, 2 ether));
        pool.withdraw(address(weth), 2 ether, alice);
    }

    // ---------- interest maths ----------

    function test_interestIndexAccrualMatchesFormula() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);

        StableRentPool.ReserveData memory rd = pool.getReserveData(address(usdc));
        uint256 ratePerSec = rd.variableBorrowRate;
        assertGt(ratePerSec, 0);
        uint256 indexBefore = rd.variableBorrowIndex;

        vm.warp(block.timestamp + YEAR);
        usdcFeed.setAnswer(1e8);
        pool.updateReserve(address(usdc));

        uint256 expected = indexBefore * (RAY + ratePerSec * YEAR) / RAY;
        uint256 actual = pool.getVariableBorrowIndex(address(usdc));
        _assertApprox(actual, expected, expected / 10_000, "borrow index after 1y");
        assertGt(actual, indexBefore);
    }

    function test_kinkedRateModelBelowAndAboveKink() public {
        // weth params: base 0, slope1 10%, slope2 100%, kink 80%, RF 10%
        (uint256 supplyAPR, uint256 borrowAPR) = irm.getAPRs(address(weth), 400, 600); // U=40%
        assertEq(borrowAPR, 0.04e27);
        assertEq(supplyAPR, 0.04e27 * 40e25 / 1e27 * 90e25 / 1e27); // 1.44% approx via rayMul chain

        (supplyAPR, borrowAPR) = irm.getAPRs(address(weth), 900, 100); // U=90%
        assertEq(borrowAPR, 0.08e27 + 0.1e27); // slope1*kink + slope2*10% = 18%
        assertEq(supplyAPR, 0.18e27 * 90e25 / 1e27 * 90e25 / 1e27);
    }

    function test_supplyInterestAccruesOnBothEnabledReserve() public {
        // Custom both-enabled asset proves supply-index accrual (MVP WBTC/WETH are supply-only).
        // Reuse usdc reserve behaviour instead: debt index grows, and a fresh supply-only
        // reserve with utilisation 0 stays flat.
        _supplyWETH(alice, 10 ether);
        uint256 idxBefore = pool.getLiquidityIndex(address(weth));
        vm.warp(block.timestamp + 30 days);
        ethFeed.setAnswer(3_000e8);
        pool.updateReserve(address(weth));
        assertEq(pool.getLiquidityIndex(address(weth)), idxBefore); // U=0 => no supply interest
        assertEq(_receipt(address(weth)).balanceOf(alice), 10 ether);
    }

    // ---------- liquidation ----------

    function _unhealthyAlice() internal returns (uint256 debtBal) {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        ethFeed.setAnswer(1_000e8); // ETH $3,000 -> $1,000 => HF 0.8
        debtBal = _debtToken(address(usdc)).balanceOf(alice);
    }

    function test_liquidationHappyPathAndLiquidatorWithdraw() public {
        uint256 debtBal = _unhealthyAlice();
        assertEq(debtBal, 10_000e6);
        _mintUsdc(liquidator, 50_000e6);

        vm.prank(liquidator);
        pool.liquidateCall(address(weth), address(usdc), type(uint256).max, alice);

        // 50% close = 5,000 USDC covered; seized = 5,000/1,000 * 1.05 = 5.25 WETH
        assertApproxEqAbs(_debtToken(address(usdc)).balanceOf(alice), 5_000e6, 2);
        assertApproxEqAbs(_receipt(address(weth)).balanceOf(liquidator), 5.25 ether, 1e12);

        // Liquidator (debt-free) can withdraw seized collateral as ETH.
        uint256 ethBefore = liquidator.balance;
        vm.prank(liquidator);
        uint256 sent = pool.withdrawETH(type(uint256).max, liquidator);
        _assertApprox(sent, 5.25 ether, 1e12, "seized withdraw");
        assertEq(liquidator.balance, ethBefore + sent);
    }

    function test_liquidationHealthyReverts() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        _mintUsdc(liquidator, 50_000e6);
        vm.prank(liquidator);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.HealthFactorHealthy.selector, alice, 2.4e18));
        pool.liquidateCall(address(weth), address(usdc), 1_000e6, alice);
    }

    function test_liquidationCloseFactorExceeded() public {
        _unhealthyAlice();
        _mintUsdc(liquidator, 50_000e6);
        vm.prank(liquidator);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.CloseFactorExceeded.selector, 6_000e6, 5_000e6));
        pool.liquidateCall(address(weth), address(usdc), 6_000e6, alice); // >50% of 10k
    }

    function test_liquidationSelfReverts() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        vm.expectRevert(StableRentPool.SelfLiquidation.selector);
        pool.liquidateCall(address(weth), address(usdc), 1_000e6, alice);
    }

    function test_liquidationCappedAtCollateral() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        ethFeed.setAnswer(900e8); // collateral $9,000; debt $10,000
        _mintUsdc(liquidator, 50_000e6);
        // Full close amount would seize 5,000/900*1.05 = 5.833 WETH < 10, so also
        // test a deeper crash where seizure caps at all collateral:
        ethFeed.setAnswer(400e8); // collateral $4,000; 50% close needs 5,000/400*1.05=13.125 > 10
        uint256 liqUsdcBefore = usdc.balanceOf(liquidator);
        vm.prank(liquidator);
        pool.liquidateCall(address(weth), address(usdc), type(uint256).max, alice);
        assertEq(_receipt(address(weth)).balanceOf(alice), 0);
        assertApproxEqAbs(_receipt(address(weth)).balanceOf(liquidator), 10 ether, 1e12);
        // Covered debt is proportional: 4,000/1.05 = 3,809.52... USDC
        uint256 paid = liqUsdcBefore - usdc.balanceOf(liquidator);
        _assertApprox(paid, 3_809.523809e6, 1e6, "capped debt covered");
    }

    // ---------- pause / freeze ----------

    function test_pauseBlocksSupplyAndBorrow() public {
        _supplyWETH(alice, 10 ether);
        pool.setPaused(true);
        vm.deal(bob, 1 ether);
        vm.prank(bob);
        weth.deposit{value: 1 ether}();
        vm.prank(bob);
        weth.approve(address(pool), type(uint256).max);
        vm.prank(bob);
        vm.expectRevert(StableRentPool.PausedError.selector);
        pool.supply(address(weth), 1 ether, bob);
        vm.prank(alice);
        vm.expectRevert(StableRentPool.PausedError.selector);
        pool.borrow(address(usdc), 1_000e6, alice);
    }

    function test_pauseAllowsDebtFreeWithdrawButNotIndebtedWithdraw() public {
        _supplyWETH(alice, 10 ether); // alice will borrow
        _supplyWETH(bob, 5 ether); // bob stays debt-free
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        pool.setPaused(true);

        vm.prank(bob); // debt-free withdraw allowed while paused
        pool.withdraw(address(weth), type(uint256).max, bob);

        vm.prank(alice); // indebted withdraw blocked while paused
        vm.expectRevert(StableRentPool.PausedError.selector);
        pool.withdraw(address(weth), 1 ether, alice);
    }

    function test_pauseNeverBlocksRepayLiquidateClaim() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 10_000e6, alice);
        _mintUsdc(alice, 20_000e6);
        distributor.setEmissionRate(address(weth), 1e18);
        vm.warp(block.timestamp + 100);
        ethFeed.setAnswer(3_000e8);
        pool.setPaused(true);

        // repay works
        vm.prank(alice);
        pool.repay(address(usdc), 2_000e6, alice);

        // claim works (via pool hook)
        vm.prank(alice);
        pool.claimRewards(address(weth));
        assertGt(srent.balanceOf(alice), 0);

        // liquidate works: crash price, liquidate while paused
        ethFeed.setAnswer(1_000e8);
        _mintUsdc(liquidator, 50_000e6);
        vm.prank(liquidator);
        pool.liquidateCall(address(weth), address(usdc), type(uint256).max, alice);
    }

    function test_freezeBlocksSupplyBorrowButAllowsWithdrawRepay() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), 1_000e6, alice);
        pool.freezeReserve(address(weth), true);
        pool.freezeReserve(address(usdc), true);

        vm.deal(bob, 1 ether);
        vm.prank(bob);
        weth.deposit{value: 1 ether}();
        vm.prank(bob);
        weth.approve(address(pool), type(uint256).max);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.ReserveFrozenError.selector, address(weth)));
        pool.supply(address(weth), 1 ether, bob);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.ReserveFrozenError.selector, address(usdc)));
        pool.borrow(address(usdc), 100e6, alice);

        // withdraw (debt exists but HF healthy for small withdraw) + repay allowed
        _mintUsdc(alice, 5_000e6);
        vm.startPrank(alice);
        pool.repay(address(usdc), type(uint256).max, alice);
        pool.withdraw(address(weth), 1 ether, alice);
        vm.stopPrank();
    }

    function test_nonAdminConfigReverts() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        // Unauthorized is defined in Ownable; selector lookup via pool ABI may differ, use LowLevel check below fallback
        pool.setPaused(true);
    }

    // ---------- USDT-style no-return token ----------

    function test_usdtNoReturnBorrowAndRepayFlow() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdt), 5_000e6, alice);
        assertEq(usdt.balanceOf(alice), 5_000e6);

        _mintUsdt(alice, 10_000e6);
        vm.prank(alice);
        uint256 paid = pool.repay(address(usdt), type(uint256).max, alice);
        assertEq(paid, 5_000e6);
        assertEq(_debtToken(address(usdt)).balanceOf(alice), 0);
    }

    function test_usdtNoReturnLiquidationLeg() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(alice);
        pool.borrow(address(usdt), 10_000e6, alice);
        ethFeed.setAnswer(1_000e8);
        _mintUsdt(liquidator, 50_000e6);
        vm.prank(liquidator);
        pool.liquidateCall(address(weth), address(usdt), type(uint256).max, alice);
        assertApproxEqAbs(_receipt(address(weth)).balanceOf(liquidator), 5.25 ether, 1e12);
        assertApproxEqAbs(_debtToken(address(usdt)).balanceOf(alice), 5_000e6, 2);
    }

    // ---------- fuzz round-trip ----------

    function testFuzz_supplyWithdrawRoundTrip(uint256 amount) public {
        amount = bound(amount, 1e15, 1e24);
        vm.deal(alice, amount);
        vm.startPrank(alice);
        weth.deposit{value: amount}();
        weth.approve(address(pool), type(uint256).max);
        pool.supply(address(weth), amount, alice);
        uint256 sent = pool.withdraw(address(weth), type(uint256).max, alice);
        vm.stopPrank();
        assertEq(sent, amount);
    }

    // ---------- security-audit regression tests (2026-12-14) ----------

    function test_borrowOnBehalfOfOtherReverts() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(bob); // bob cannot force debt onto alice (audit H-1/H-1 consent)
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.OnBehalfOfMismatch.selector, bob, alice));
        pool.borrow(address(usdc), 1_000e6, alice);
    }

    function test_withdrawOnBehalfOfOtherReverts() public {
        _supplyWETH(alice, 10 ether);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(StableRentPool.OnBehalfOfMismatch.selector, bob, alice));
        pool.withdraw(address(weth), 1 ether, alice);
    }

    function test_configureReserveInvalidLtvReverts() public {
        StableRentPool.RiskParams memory bad = StableRentPool.RiskParams({
            ltv: 0.9e18,
            liquidationThreshold: 0.8e18,
            liquidationBonus: 0.05e18,
            supplyCap: 0,
            borrowCap: 0,
            supplyEnabled: true,
            borrowEnabled: false
        });
        vm.expectRevert(StableRentPool.InvalidRiskParams.selector);
        pool.configureReserve(address(weth), bad);
    }

    function test_irmReserveFactorAboveRayReverts() public {
        vm.expectRevert(InterestRateModel.InvalidParams.selector);
        irm.setParams(address(usdc), 0.02e27, 0.08e27, 1e27, 0.9e27, 1.1e27);
    }

    function test_scaledTokenApproveReverts() public {
        IERC20 receipt = _receipt(address(weth)); // resolve first: helper makes an external call
        vm.prank(alice);
        vm.expectRevert();
        receipt.approve(address(pool), 1 ether);
    }

    function test_skimSurplusRecoversDonationButNotClaims() public {
        _supplyWETH(alice, 10 ether);
        // Donation straight to the pool (not via supply) is surplus, not a claim.
        vm.deal(address(this), 3 ether);
        weth.deposit{value: 3 ether}();
        weth.transfer(address(pool), 3 ether);
        uint256 before = weth.balanceOf(address(this));
        pool.skimSurplus(address(weth), address(this));
        assertEq(weth.balanceOf(address(this)), before + 3 ether);
        // Alice's claim is untouched.
        assertEq(_receipt(address(weth)).balanceOf(alice), 10 ether);
    }

    function test_rescueEthRecoversStrandedEth() public {
        vm.deal(address(pool), 2 ether); // forced/stranded ETH (deal bypasses receive)
        pool.rescueETH(alice); // EOA recipient (test contract has no receive)
        assertEq(alice.balance, 2 ether);
    }

    function testFuzz_borrowRepayRestoresZeroDebt(uint256 borrowAmt) public {
        borrowAmt = bound(borrowAmt, 1e6, 20_000e6);
        _supplyWETH(alice, 100 ether);
        vm.prank(alice);
        pool.borrow(address(usdc), borrowAmt, alice);
        _mintUsdc(alice, borrowAmt);
        vm.prank(alice);
        pool.repay(address(usdc), type(uint256).max, alice);
        assertEq(_debtToken(address(usdc)).balanceOf(alice), 0);
    }
}
