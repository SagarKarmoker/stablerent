// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {WadRayMath} from "./libraries/WadRayMath.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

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
    error InvalidHeartbeat(uint256 heartbeat);
    error InvalidFeedDecimals(address asset, uint8 decimals);

    uint256 public constant DEFAULT_HEARTBEAT = 24 hours;
    uint256 public constant MAX_HEARTBEAT = 7 days; // staleness can never be disabled beyond a week
    uint256 public constant FALLBACK_MAX_AGE = 7 days; // static fallbacks expire (audit H-1)

    mapping(address => address) public feeds;
    mapping(address => uint256) public heartbeats; // 0 = default
    mapping(address => uint256) public fallbackPrices; // wad USD, local/dev only
    mapping(address => uint256) public fallbackSetAt; // expiry anchor for fallbackPrices
    uint256 public defaultHeartbeat = DEFAULT_HEARTBEAT;

    event FeedSet(address indexed asset, address indexed aggregator);
    event HeartbeatSet(address indexed asset, uint256 heartbeat);
    event DefaultHeartbeatSet(uint256 heartbeat);
    event FallbackPriceSet(address indexed asset, uint256 priceWad);

    function setFeed(address asset, address aggregator) external onlyOwner {
        if (asset == address(0) || aggregator == address(0)) revert ZeroAddress(); // clearing a feed is not allowed (would silently activate fallback)
        feeds[asset] = aggregator;
        emit FeedSet(asset, aggregator);
    }

    function setHeartbeat(address asset, uint256 heartbeat) external onlyOwner {
        if (heartbeat > MAX_HEARTBEAT) revert InvalidHeartbeat(heartbeat); // 0 = use default (sentinel)
        heartbeats[asset] = heartbeat;
        emit HeartbeatSet(asset, heartbeat);
    }

    function setDefaultHeartbeat(uint256 heartbeat) external onlyOwner {
        if (heartbeat == 0 || heartbeat > MAX_HEARTBEAT) revert InvalidHeartbeat(heartbeat);
        defaultHeartbeat = heartbeat;
        emit DefaultHeartbeatSet(heartbeat);
    }

    function setFallbackPrice(address asset, uint256 priceWad) external onlyOwner {
        if (asset == address(0)) revert ZeroAddress();
        if (priceWad == 0 || priceWad > 1_000_000e18) revert InvalidPrice(asset, int256(priceWad));
        fallbackPrices[asset] = priceWad;
        fallbackSetAt[asset] = block.timestamp;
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
            uint256 setAt = fallbackSetAt[asset];
            if (setAt == 0 || block.timestamp - setAt > FALLBACK_MAX_AGE) {
                revert StalePrice(asset, setAt, FALLBACK_MAX_AGE); // static prices expire — never live forever
            }
            return fallbackPrice;
        }
        (uint80 roundId, int256 answer,, uint256 updatedAt, uint80 answeredInRound) =
            IAggregatorV3(feed).latestRoundData();
        if (answer <= 0) revert InvalidPrice(asset, answer);
        if (roundId == 0 || answeredInRound < roundId) revert IncompleteRound(asset);
        uint256 heartbeat = getHeartbeat(asset);
        if (updatedAt == 0 || updatedAt > block.timestamp || block.timestamp - updatedAt > heartbeat) {
            revert StalePrice(asset, updatedAt, heartbeat);
        }
        uint8 feedDecimals = IAggregatorV3(feed).decimals();
        if (feedDecimals > 18) revert InvalidFeedDecimals(asset, feedDecimals);
        uint256 price = uint256(answer);
        if (feedDecimals < 18) {
            price = Math.mulDiv(price, WadRayMath.pow10(18 - feedDecimals), 1);
        }
        return price;
    }
}
