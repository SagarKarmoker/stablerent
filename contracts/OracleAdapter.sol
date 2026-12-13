// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {WadRayMath} from "./libraries/WadRayMath.sol";

interface IAggregatorV3 {
    function decimals() external view returns (uint8);
    function latestRoundData()
        external
        view
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound);
}

/// @notice Chainlink adapter: wad USD price, staleness + validity checks (doc 03 §6).
contract OracleAdapter is Ownable {
    error ZeroAddress();

    constructor() Ownable(msg.sender) {}
    error FeedNotSet(address asset);
    error InvalidPrice(address asset, int256 answer);
    error IncompleteRound(address asset);
    error StalePrice(address asset, uint256 updatedAt, uint256 heartbeat);

    uint256 public constant DEFAULT_HEARTBEAT = 24 hours;

    mapping(address => address) public feeds;
    mapping(address => uint256) public heartbeats; // 0 = default
    mapping(address => uint256) public fallbackPrices; // wad USD, local/dev only
    uint256 public defaultHeartbeat = DEFAULT_HEARTBEAT;

    event FeedSet(address indexed asset, address indexed aggregator);
    event HeartbeatSet(address indexed asset, uint256 heartbeat);
    event DefaultHeartbeatSet(uint256 heartbeat);
    event FallbackPriceSet(address indexed asset, uint256 priceWad);

    function setFeed(address asset, address aggregator) external onlyOwner {
        if (asset == address(0)) revert ZeroAddress();
        feeds[asset] = aggregator;
        emit FeedSet(asset, aggregator);
    }

    function setHeartbeat(address asset, uint256 heartbeat) external onlyOwner {
        heartbeats[asset] = heartbeat;
        emit HeartbeatSet(asset, heartbeat);
    }

    function setDefaultHeartbeat(uint256 heartbeat) external onlyOwner {
        defaultHeartbeat = heartbeat;
        emit DefaultHeartbeatSet(heartbeat);
    }

    function setFallbackPrice(address asset, uint256 priceWad) external onlyOwner {
        fallbackPrices[asset] = priceWad;
        emit FallbackPriceSet(asset, priceWad);
    }

    function getHeartbeat(address asset) public view returns (uint256) {
        uint256 hb = heartbeats[asset];
        return hb == 0 ? defaultHeartbeat : hb;
    }

    function getPrice(address asset) external view returns (uint256 priceWadUSD) {
        address feed = feeds[asset];
        if (feed == address(0)) {
            uint256 fallbackPrice = fallbackPrices[asset];
            if (fallbackPrice == 0) revert FeedNotSet(asset);
            return fallbackPrice;
        }
        (uint80 roundId, int256 answer,, uint256 updatedAt, uint80 answeredInRound) =
            IAggregatorV3(feed).latestRoundData();
        if (answer <= 0) revert InvalidPrice(asset, answer);
        if (answeredInRound < roundId) revert IncompleteRound(asset);
        uint256 heartbeat = getHeartbeat(asset);
        if (updatedAt == 0 || block.timestamp - updatedAt > heartbeat) {
            revert StalePrice(asset, updatedAt, heartbeat);
        }
        uint8 feedDecimals = IAggregatorV3(feed).decimals();
        uint256 price = uint256(answer);
        if (feedDecimals < 18) {
            price = price * WadRayMath.pow10(18 - feedDecimals);
        } else if (feedDecimals > 18) {
            price = price / WadRayMath.pow10(feedDecimals - 18);
        }
        return price;
    }
}
