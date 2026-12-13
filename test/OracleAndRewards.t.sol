// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {StableRentTestBase} from "./StableRentTestBase.sol";
import {OracleAdapter} from "../contracts/OracleAdapter.sol";
import {RewardDistributor} from "../contracts/RewardDistributor.sol";
import {MockPriceFeed} from "../contracts/mocks/MockPriceFeed.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract OracleTest is StableRentTestBase {
    function test_getPriceNormalisesDecimals() public view {
        assertEq(oracle.getPrice(address(wbtc)), 65_000e18);
        assertEq(oracle.getPrice(address(weth)), 3_000e18);
        assertEq(oracle.getPrice(address(usdc)), 1e18);
    }

    function test_getPriceSixDecimalFeed() public {
        MockPriceFeed six = new MockPriceFeed(6, 3_000e6);
        oracle.setFeed(address(weth), address(six));
        assertEq(oracle.getPrice(address(weth)), 3_000e18);
    }

    function test_stalePriceReverts() public {
        vm.warp(block.timestamp + 1 hours + 1); // WETH heartbeat 1h, no refresh
        vm.expectRevert(abi.encodeWithSelector(OracleAdapter.StalePrice.selector, address(weth), 1_000_000, 3600));
        oracle.getPrice(address(weth));
    }

    function test_stalePriceBlocksBorrow() public {
        _supplyWETH(alice, 10 ether);
        vm.warp(block.timestamp + 25 hours); // USDC heartbeat 24h exceeded
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(OracleAdapter.StalePrice.selector, address(weth), 1_000_000, 3600));
        pool.borrow(address(usdc), 1_000e6, alice);
    }

    function test_zeroPriceReverts() public {
        ethFeed.setAnswer(0);
        vm.expectRevert(abi.encodeWithSelector(OracleAdapter.InvalidPrice.selector, address(weth), int256(0)));
        oracle.getPrice(address(weth));
    }

    function test_negativePriceReverts() public {
        ethFeed.setAnswer(-1);
        vm.expectRevert(abi.encodeWithSelector(OracleAdapter.InvalidPrice.selector, address(weth), int256(-1)));
        oracle.getPrice(address(weth));
    }

    function test_incompleteRoundReverts() public {
        ethFeed.setAnsweredInRound(0);
        vm.expectRevert(abi.encodeWithSelector(OracleAdapter.IncompleteRound.selector, address(weth)));
        oracle.getPrice(address(weth));
    }

    function test_feedNotSetReverts() public {
        address orphan = makeAddr("orphan");
        vm.expectRevert(abi.encodeWithSelector(OracleAdapter.FeedNotSet.selector, orphan));
        oracle.getPrice(orphan);
    }

    function test_fallbackPriceOnAnvilStyle() public {
        address asset = makeAddr("asset");
        oracle.setFallbackPrice(asset, 42e18);
        assertEq(oracle.getPrice(asset), 42e18);
    }

    function test_fallbackPriceExpires() public {
        address asset = makeAddr("asset2");
        oracle.setFallbackPrice(asset, 42e18);
        vm.warp(block.timestamp + 7 days + 1); // static fallback must never live forever (audit H-1)
        vm.expectRevert();
        oracle.getPrice(asset);
    }

    function test_futureUpdatedAtRevertsStale() public {
        ethFeed.setUpdatedAt(block.timestamp + 1000); // broken/malicious future timestamp (audit L-1)
        vm.expectRevert();
        oracle.getPrice(address(weth));
        ethFeed.setUpdatedAt(block.timestamp);
    }

    function test_nonAdminSetFeedReverts() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        oracle.setFeed(address(weth), address(ethFeed));
    }
}

contract RewardsTest is StableRentTestBase {
    function test_rewardsAccrueAndClaimSoleSupplier() public {
        distributor.setEmissionRate(address(weth), 1e18); // 1 SRENT/sec
        _supplyWETH(alice, 10 ether);
        vm.warp(block.timestamp + 100);
        ethFeed.setAnswer(3_000e8);

        uint256 pending = distributor.pendingRewards(alice, address(weth));
        assertEq(pending, 100e18);

        vm.prank(alice);
        distributor.claim(address(weth));
        assertEq(srent.balanceOf(alice), 100e18);
        assertEq(distributor.pendingRewards(alice, address(weth)), 0);
    }

    function test_doubleClaimReverts() public {
        distributor.setEmissionRate(address(weth), 1e18);
        _supplyWETH(alice, 10 ether);
        vm.warp(block.timestamp + 10);
        ethFeed.setAnswer(3_000e8);
        vm.startPrank(alice);
        distributor.claim(address(weth));
        vm.expectRevert(abi.encodeWithSelector(RewardDistributor.NothingToClaim.selector, alice, address(weth)));
        distributor.claim(address(weth));
        vm.stopPrank();
    }

    function test_rewardsSplitProRata() public {
        distributor.setEmissionRate(address(weth), 1e18);
        _supplyWETH(alice, 10 ether);
        _supplyWETH(bob, 30 ether);
        vm.warp(block.timestamp + 100);
        ethFeed.setAnswer(3_000e8);
        assertEq(distributor.pendingRewards(alice, address(weth)), 25e18);
        assertEq(distributor.pendingRewards(bob, address(weth)), 75e18);
    }

    function test_zeroSupplyPausesEmissions() public {
        distributor.setEmissionRate(address(weth), 1e18);
        vm.warp(block.timestamp + 1_000); // nobody supplied: no retroactive credit
        ethFeed.setAnswer(3_000e8);
        _supplyWETH(alice, 10 ether);
        assertEq(distributor.pendingRewards(alice, address(weth)), 0);
        vm.warp(block.timestamp + 50);
        ethFeed.setAnswer(3_000e8);
        // Note: rewards settle on pool interactions; pending view projects accrual.
        assertApproxEqAbs(distributor.pendingRewards(alice, address(weth)), 50e18, 2);
    }

    function test_emissionRateChangeSettlesFirst() public {
        uint256 t0 = block.timestamp;
        _supplyWETH(alice, 10 ether);
        distributor.setEmissionRate(address(weth), 1e18);
        vm.warp(t0 + 100);
        ethFeed.setAnswer(3_000e8);
        // Changing the rate must settle the first 100s at the OLD rate (1 SRENT/s).
        // If it did not settle first, the claim below would pay 200 SRENT (2/s x 100s).
        distributor.setEmissionRate(address(weth), 2e18);
        vm.prank(alice);
        distributor.claim(address(weth));
        assertEq(srent.balanceOf(alice), 100e18);
    }

    function test_claimAll() public {
        distributor.setEmissionRate(address(weth), 1e18);
        distributor.setEmissionRate(address(wbtc), 1e18);
        _supplyWETH(alice, 10 ether);
        _supplyWBTC(alice, 1e8);
        vm.warp(block.timestamp + 100);
        ethFeed.setAnswer(3_000e8);
        wbtcFeed.setAnswer(65_000e8);
        vm.prank(alice);
        distributor.claimAll();
        assertEq(srent.balanceOf(alice), 200e18);
    }

    function test_rewardsExhaustedPaysPartialAndKeepsResidual() public {
        distributor.setEmissionRate(address(weth), 1e21); // huge emission
        _supplyWETH(alice, 10 ether);
        vm.warp(block.timestamp + 100_000); // pending 100M > 80M budget
        ethFeed.setAnswer(3_000e8);
        vm.prank(alice);
        distributor.claim(address(weth)); // partial: pays the available 80M budget (audit M-3)
        assertEq(srent.balanceOf(alice), 80_000_000e18);
        assertEq(distributor.pendingRewards(alice, address(weth)), 20_000_000e18, "residual stays accrued");
        // With the budget empty, a further claim reverts RewardsExhausted.
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(RewardDistributor.RewardsExhausted.selector, 20_000_000e18, 0));
        distributor.claim(address(weth));
    }

    function test_settleOnWithdrawCrystallisesRewards() public {
        distributor.setEmissionRate(address(weth), 1e18);
        _supplyWETH(alice, 10 ether);
        vm.warp(block.timestamp + 100);
        ethFeed.setAnswer(3_000e8);
        vm.prank(alice);
        pool.withdraw(address(weth), type(uint256).max, alice);
        // After full withdraw, accrued (settled) rewards remain claimable.
        assertEq(distributor.pendingRewards(alice, address(weth)), 100e18);
        vm.prank(alice);
        distributor.claim(address(weth));
        assertEq(srent.balanceOf(alice), 100e18);
    }

    function test_rewardsDoNotAccrueAfterWithdraw() public {
        distributor.setEmissionRate(address(weth), 1e18);
        _supplyWETH(alice, 10 ether);
        vm.warp(block.timestamp + 100);
        ethFeed.setAnswer(3_000e8);
        vm.startPrank(alice);
        pool.withdraw(address(weth), type(uint256).max, alice);
        distributor.claim(address(weth));
        vm.warp(block.timestamp + 100);
        ethFeed.setAnswer(3_000e8);
        assertEq(distributor.pendingRewards(alice, address(weth)), 0);
        vm.stopPrank();
    }

    function test_claimViaPoolHook() public {
        distributor.setEmissionRate(address(weth), 1e18);
        _supplyWETH(alice, 10 ether);
        vm.warp(block.timestamp + 10);
        ethFeed.setAnswer(3_000e8);
        vm.prank(alice);
        pool.claimRewards(address(weth));
        assertEq(srent.balanceOf(alice), 10e18);
    }

    function test_srentFixedSupply() public view {
        assertEq(srent.totalSupply(), 100_000_000e18);
        assertEq(srent.balanceOf(address(distributor)), 80_000_000e18);
        assertEq(srent.name(), "StableRent Token");
        assertEq(srent.symbol(), "SRENT");
        assertEq(srent.decimals(), 18);
    }
}
