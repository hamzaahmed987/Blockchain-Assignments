// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title MockPriceFeed
/// @notice A Chainlink AggregatorV3-style price feed with a settable price.
/// @dev The engine only ever reads `latestRoundData`, exactly as it would
///      read a real Chainlink ETH/USD feed. Chainlink USD feeds report the
///      answer with 8 decimals, so an ETH price of $2,000 arrives as
///      2000 * 1e8 = 200_000_000_000. Tests move the price with
///      `updateAnswer` to simulate the market crashing and to watch health
///      factors and liquidations react.
contract MockPriceFeed {
    /// @notice Emitted whenever the reported price changes.
    event AnswerUpdated(int256 indexed current, uint256 indexed roundId, uint256 updatedAt);

    /// @notice Number of decimals in the answer: 8, like Chainlink USD feeds.
    uint8 public constant decimals = 8;

    /// @notice Human-readable feed description, like a real Chainlink feed.
    string public constant description = "ETH / USD (mock)";

    /// @notice Latest price answer, scaled by 1e8 (for example 2000e8 = $2,000).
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
    /// @param newAnswer New price with 8 decimals, e.g. 900e8 for $900.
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
