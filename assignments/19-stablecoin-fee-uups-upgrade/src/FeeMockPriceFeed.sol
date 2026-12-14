// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title FeeMockPriceFeed
/// @notice Chainlink AggregatorV3-style ETH/USD feed with a settable price,
///         used to value collateral in Assignment 19.
/// @dev Answers carry 8 decimals like real Chainlink USD feeds: $2,000 is
///      reported as 2000e8. The engine lifts the answer to 18 decimals
///      before doing any dollar maths.
contract FeeMockPriceFeed {
    /// @notice Emitted whenever the reported price changes.
    event AnswerUpdated(int256 indexed current, uint256 indexed roundId, uint256 updatedAt);

    /// @notice Number of decimals in the answer: 8, like Chainlink USD feeds.
    uint8 public constant decimals = 8;

    /// @notice Human-readable feed description.
    string public constant description = "ETH / USD (mock, assignment 19)";

    /// @notice Latest price answer, scaled by 1e8 (2000e8 = $2,000).
    int256 public latestAnswer;

    /// @notice Round counter, incremented on every price update.
    uint80 public latestRound;

    /// @notice Timestamp of the latest price update.
    uint256 public latestTimestamp;

    /// @notice Deploys the feed with an initial price.
    /// @param initialAnswer Starting price with 8 decimals, e.g. 2000e8.
    constructor(int256 initialAnswer) {
        latestAnswer = initialAnswer;
        latestRound = 1;
        latestTimestamp = block.timestamp;
    }

    /// @notice Sets a new price, simulating a market move.
    /// @param newAnswer New price with 8 decimals, e.g. 1500e8 for $1,500.
    function updateAnswer(int256 newAnswer) external {
        latestAnswer = newAnswer;
        latestRound += 1;
        latestTimestamp = block.timestamp;
        emit AnswerUpdated(newAnswer, latestRound, block.timestamp);
    }

    /// @notice Returns the latest price round, in Chainlink's exact format.
    /// @return roundId Identifier of the current round.
    /// @return answer Price with 8 decimals (2000e8 means $2,000).
    /// @return startedAt Timestamp when the round started.
    /// @return updatedAt Timestamp when the answer was last updated.
    /// @return answeredInRound Round in which the answer was computed.
    function latestRoundData()
        external
        view
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        return (latestRound, latestAnswer, latestTimestamp, latestTimestamp, latestRound);
    }
}
