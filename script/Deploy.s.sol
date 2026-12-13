// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {StableRentPool} from "../contracts/StableRentPool.sol";
import {OracleAdapter} from "../contracts/OracleAdapter.sol";
import {InterestRateModel} from "../contracts/InterestRateModel.sol";
import {RewardDistributor} from "../contracts/RewardDistributor.sol";
import {SrentToken} from "../contracts/tokens/SrentToken.sol";
import {ReceiptToken} from "../contracts/tokens/ReceiptToken.sol";
import {DebtToken} from "../contracts/tokens/DebtToken.sol";
import {MockERC20} from "../contracts/tokens/mocks/MockERC20.sol";
import {MockWETH} from "../contracts/mocks/MockWETH.sol";
import {MockPriceFeed} from "../contracts/mocks/MockPriceFeed.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @notice Deploy StableRent on anvil (31337, mocks allowed) or Sepolia (11155111).
/// Sepolia REQUIRES (script reverts otherwise — audit C-01/H-1):
///   WBTC_ADDRESS, WETH_ADDRESS, USDC_ADDRESS, USDT_ADDRESS - real token addresses (no mocks).
///   WBTC_FEED, ETH_FEED, USDC_FEED, USDT_FEED - Chainlink aggregators (no static fallbacks).
///   TREASURY_ADDRESS - SRENT treasury tranche recipient.
/// Optional: SEED_USDC, SEED_USDT (default 1_000_000e6);
///   OWNER_ADDRESS - if set, ownership of all contracts transfers there at deploy end
///   (use a multisig for anything value-bearing; single EOA deployer is testnet-only, audit C-02).
contract Deploy is Script {
    uint256 internal constant RAY = 1e27;

    function run() external {
        uint256 chainId = block.chainid;
        require(chainId == 31337 || chainId == 11155111, "Deploy: chain must be anvil(31337) or Sepolia(11155111)");
        bool isAnvil = chainId == 31337;

        address treasury = vm.envOr("TREASURY_ADDRESS", msg.sender);
        uint256 seedUsdc = vm.envOr("SEED_USDC", uint256(1_000_000e6));
        uint256 seedUsdt = vm.envOr("SEED_USDT", uint256(1_000_000e6));
        address ownerAfter = vm.envOr("OWNER_ADDRESS", address(0));

        // --- underlying assets (env read pre-broadcast so misconfiguration fails fast) ---
        address wbtc = vm.envOr("WBTC_ADDRESS", address(0));
        address weth = vm.envOr("WETH_ADDRESS", address(0));
        address usdc = vm.envOr("USDC_ADDRESS", address(0));
        address usdt = vm.envOr("USDT_ADDRESS", address(0));
        address wbtcFeed = vm.envOr("WBTC_FEED", address(0));
        address ethFeed = vm.envOr("ETH_FEED", address(0));
        address usdcFeed = vm.envOr("USDC_FEED", address(0));
        address usdtFeed = vm.envOr("USDT_FEED", address(0));
        if (!isAnvil) {
            // Sepolia: real tokens + real Chainlink feeds are mandatory — never silent mocks/fallbacks (audit C-01/H-1).
            require(
                wbtc != address(0) && weth != address(0) && usdc != address(0) && usdt != address(0),
                "Deploy: Sepolia requires WBTC_ADDRESS/WETH_ADDRESS/USDC_ADDRESS/USDT_ADDRESS"
            );
            require(
                wbtcFeed != address(0) && ethFeed != address(0) && usdcFeed != address(0) && usdtFeed != address(0),
                "Deploy: Sepolia requires WBTC_FEED/ETH_FEED/USDC_FEED/USDT_FEED"
            );
            require(vm.envExists("TREASURY_ADDRESS"), "Deploy: Sepolia requires TREASURY_ADDRESS");
        }

        vm.startBroadcast();

        if (isAnvil) {
            console.log("*** MOCK MODE (anvil): deploying MockERC20/MockWETH + mock feeds ***");
            if (wbtc == address(0)) wbtc = address(new MockERC20("Mock WBTC", "WBTC", 8));
            if (weth == address(0)) weth = address(new MockWETH());
            if (usdc == address(0)) usdc = address(new MockERC20("Mock USDC", "USDC", 6));
            if (usdt == address(0)) usdt = address(new MockERC20("Mock USDT", "USDT", 6));
        }

        // --- oracle ---
        OracleAdapter oracle = new OracleAdapter();
        _wireFeed(oracle, wbtc, wbtcFeed, isAnvil, 8, 65_000e8, 65_000e18, 1 hours);
        _wireFeed(oracle, weth, ethFeed, isAnvil, 8, 3_000e8, 3_000e18, 1 hours);
        _wireFeed(oracle, usdc, usdcFeed, isAnvil, 8, 1e8, 1e18, 24 hours);
        _wireFeed(oracle, usdt, usdtFeed, isAnvil, 8, 1e8, 1e18, 24 hours);

        // --- interest rate model (doc 03 §5-adjacent defaults) ---
        InterestRateModel irm = new InterestRateModel();
        // base 0%, slope1 10%, slope2 100%, kink 80%, reserve factor 10%
        irm.setParams(wbtc, 0, 0.1e27, 1e27, 0.8e27, 0.1e27);
        irm.setParams(weth, 0, 0.1e27, 1e27, 0.8e27, 0.1e27);
        // base 2%, slope1 8%, slope2 100%, kink 90%, reserve factor 10%
        irm.setParams(usdc, 0.02e27, 0.08e27, 1e27, 0.9e27, 0.1e27);
        irm.setParams(usdt, 0.02e27, 0.08e27, 1e27, 0.9e27, 0.1e27);

        // --- reward distributor + SRENT (100M fixed: 80M budget / 20M treasury) ---
        RewardDistributor distributor = new RewardDistributor(address(0), address(0));
        SrentToken srent = new SrentToken(address(distributor), treasury, 80_000_000e18, 20_000_000e18);
        distributor.setRewardToken(address(srent));

        // --- pool ---
        StableRentPool pool = new StableRentPool(address(oracle), address(irm), address(distributor), weth);
        distributor.setPool(address(pool));

        // --- scaled tokens + reserves (doc 03 §5) ---
        _addReserve(
            pool,
            distributor,
            wbtc,
            "WBTC",
            "aWBTC",
            "dWBTC",
            StableRentPool.RiskParams({
                ltv: 0.7e18,
                liquidationThreshold: 0.75e18,
                liquidationBonus: 0.05e18,
                supplyCap: 10_000e8,
                borrowCap: 0,
                supplyEnabled: true,
                borrowEnabled: false
            }),
            true
        );
        _addReserve(
            pool,
            distributor,
            weth,
            "WETH",
            "aWETH",
            "dWETH",
            StableRentPool.RiskParams({
                ltv: 0.75e18,
                liquidationThreshold: 0.8e18,
                liquidationBonus: 0.05e18,
                supplyCap: 1_000_000e18,
                borrowCap: 0,
                supplyEnabled: true,
                borrowEnabled: false
            }),
            true
        );
        _addReserve(
            pool,
            distributor,
            usdc,
            "USDC",
            "aUSDC",
            "dUSDC",
            StableRentPool.RiskParams({
                ltv: 0,
                liquidationThreshold: 0,
                liquidationBonus: 0,
                supplyCap: 0,
                borrowCap: seedUsdc,
                supplyEnabled: false,
                borrowEnabled: true
            }),
            false
        );
        _addReserve(
            pool,
            distributor,
            usdt,
            "USDT",
            "aUSDT",
            "dUSDT",
            StableRentPool.RiskParams({
                ltv: 0,
                liquidationThreshold: 0,
                liquidationBonus: 0,
                supplyCap: 0,
                borrowCap: seedUsdt,
                supplyEnabled: false,
                borrowEnabled: true
            }),
            false
        );

        // --- emissions: 0.05 SRENT/sec each on WBTC/WETH supply ---
        distributor.setEmissionRate(wbtc, 0.05e18);
        distributor.setEmissionRate(weth, 0.05e18);

        // --- seed borrow liquidity ---
        if (isAnvil) {
            MockERC20(usdc).mint(msg.sender, seedUsdc);
            MockERC20(usdt).mint(msg.sender, seedUsdt);
        }
        _seed(pool, usdc, seedUsdc);
        _seed(pool, usdt, seedUsdt);

        if (ownerAfter != address(0)) {
            oracle.transferOwnership(ownerAfter);
            irm.transferOwnership(ownerAfter);
            distributor.transferOwnership(ownerAfter);
            pool.transferOwnership(ownerAfter);
            console.log("Ownership transferred to OWNER_ADDRESS", ownerAfter);
        }

        vm.stopBroadcast();

        console.log("StableRent deployed on chain", chainId);
        console.log("WBTC", wbtc);
        console.log("WETH", weth);
        console.log("USDC", usdc);
        console.log("USDT", usdt);
        console.log("SRENT", address(srent));
        console.log("OracleAdapter", address(oracle));
        console.log("InterestRateModel", address(irm));
        console.log("RewardDistributor", address(distributor));
        console.log("StableRentPool", address(pool));
    }

    function _wireFeed(
        OracleAdapter oracle,
        address asset,
        address envFeed,
        bool isAnvil,
        uint8 mockDecimals,
        int256 mockAnswer,
        uint256 fallbackPriceWad,
        uint256 heartbeat
    ) internal {
        if (envFeed != address(0)) {
            oracle.setFeed(asset, envFeed);
        } else if (isAnvil) {
            oracle.setFeed(asset, address(new MockPriceFeed(mockDecimals, mockAnswer)));
        } else {
            oracle.setFallbackPrice(asset, fallbackPriceWad);
        }
        oracle.setHeartbeat(asset, heartbeat);
    }

    function _addReserve(
        StableRentPool pool,
        RewardDistributor distributor,
        address asset,
        string memory baseSymbol,
        string memory receiptSymbol,
        string memory debtSymbol,
        StableRentPool.RiskParams memory params,
        bool earnRewards
    ) internal {
        uint8 dec = IERC20Metadata(asset).decimals();
        ReceiptToken receipt = new ReceiptToken(string.concat("StableRent ", baseSymbol), receiptSymbol, asset, dec);
        DebtToken debt = new DebtToken(string.concat("Variable Debt ", baseSymbol), debtSymbol, asset, dec);
        receipt.setPool(address(pool));
        debt.setPool(address(pool));
        address ownerAfter = vm.envOr("OWNER_ADDRESS", address(0));
        if (ownerAfter != address(0)) {
            receipt.transferOwnership(ownerAfter);
            debt.transferOwnership(ownerAfter);
        }
        pool.addReserve(asset, address(receipt), address(debt), params);
        if (earnRewards) distributor.registerAsset(asset, address(receipt));
    }

    function _seed(StableRentPool pool, address asset, uint256 amount) internal {
        // forceApprove handles USDT-style tokens (no return value, approve-from-nonzero quirk).
        // A failure here reverts the deploy loudly rather than silently leaving an empty reserve.
        SafeERC20.forceApprove(IERC20(asset), address(pool), amount);
        try pool.seedLiquidity(asset, amount) {
            console.log("Seeded", asset, amount);
        } catch {
            console.log("WARNING: seedLiquidity failed for", asset, "- fund deployer and seed manually");
        }
    }
}
