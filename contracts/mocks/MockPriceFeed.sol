// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @notice Settable Chainlink-style aggregator mock for tests/anvil.
contract MockPriceFeed {
    uint8 public decimals;
    uint80 public roundId;
    int256 public answer;
    uint256 public startedAt;
    uint256 public updatedAt;
    uint80 public answeredInRound;

    constructor(uint8 decimals_, int256 answer_) {
        decimals = decimals_;
        answer = answer_;
        roundId = 1;
        answeredInRound = 1;
        startedAt = block.timestamp;
        updatedAt = block.timestamp;
    }

    function setAnswer(int256 answer_) external {
        answer = answer_;
        roundId += 1;
        answeredInRound = roundId;
        startedAt = block.timestamp;
        updatedAt = block.timestamp;
    }

    /// @notice Set answer with explicit updatedAt (staleness tests).
    function setAnswerWithTimestamp(int256 answer_, uint256 updatedAt_) external {
        answer = answer_;
        roundId += 1;
        answeredInRound = roundId;
        startedAt = updatedAt_;
        updatedAt = updatedAt_;
    }

    function setUpdatedAt(uint256 updatedAt_) external {
        updatedAt = updatedAt_;
    }

    /// @notice Simulate an incomplete round.
    function setAnsweredInRound(uint80 answeredInRound_) external {
        answeredInRound = answeredInRound_;
    }

    function latestRoundData()
        external
        view
        returns (uint80 _roundId, int256 _answer, uint256 _startedAt, uint256 _updatedAt, uint80 _answeredInRound)
    {
        return (roundId, answer, startedAt, updatedAt, answeredInRound);
    }

    function description() external pure returns (string memory) {
        return "MockPriceFeed";
    }
}
