// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IVrfCoordinator, DecentralizedLottery} from "./DecentralizedLottery.sol";

/// @title MockVrfCoordinator
/// @notice A local stand-in for the Chainlink VRF v2.5 coordinator.
/// @dev On a live network the real coordinator verifies a VRF proof before
///      calling the consumer back. Locally there is no oracle, so this mock
///      records each request and lets a test fulfil it with a chosen word —
///      which is exactly what makes the winner deterministic and assertable
///      in tests. It implements the same {IVrfCoordinator} interface, so the
///      lottery cannot tell the difference.
contract MockVrfCoordinator is IVrfCoordinator {
    /// @notice Total requests received; also the id of the latest request,
    ///         since ids are issued sequentially starting from 1.
    uint256 public requestCount;

    /// @notice Consumer contract that made each request, by request id.
    mapping(uint256 requestId => address consumer) public consumerOf;

    /// @notice Subscription id recorded for each request, by request id.
    mapping(uint256 requestId => uint256 subId) public subscriptionOf;

    /// @notice Emitted when a consumer requests randomness.
    event RandomWordsRequested(uint256 indexed requestId, address indexed consumer, uint256 subId);

    /// @notice Emitted when a request is fulfilled with chosen words.
    event RandomWordsFulfilled(uint256 indexed requestId, uint256 word);

    /// @notice The request id was never issued by this mock.
    error MockVrfCoordinator__UnknownRequest(uint256 requestId);

    /// @notice Records a randomness request from the calling consumer.
    /// @param request The VRF request parameters sent by the consumer.
    /// @return requestId Sequential id for this request, starting at 1.
    function requestRandomWords(RandomWordsRequest calldata request) external returns (uint256 requestId) {
        requestCount += 1;
        requestId = requestCount;
        consumerOf[requestId] = msg.sender;
        subscriptionOf[requestId] = request.subId;
        emit RandomWordsRequested(requestId, msg.sender, request.subId);
    }

    /// @notice Fulfils a request with a single chosen random word.
    /// @dev Choosing the word lets a test pick the winner precisely:
    ///      `word % playerCount` is the winning index, so word 0 selects the
    ///      first player, word 1 the second, and so on.
    /// @param requestId Id returned by {requestRandomWords}.
    /// @param word The random word to deliver to the consumer.
    function fulfillRandomWords(uint256 requestId, uint256 word) external {
        uint256[] memory words = new uint256[](1);
        words[0] = word;
        fulfillWithWords(requestId, words);
    }

    /// @notice Fulfils a request with an explicit array of random words.
    /// @param requestId Id returned by {requestRandomWords}.
    /// @param words Words to deliver to the consumer's callback.
    function fulfillWithWords(uint256 requestId, uint256[] memory words) public {
        address consumer = consumerOf[requestId];
        if (consumer == address(0)) revert MockVrfCoordinator__UnknownRequest(requestId);
        // Clear the record first so one request can never be fulfilled twice,
        // mirroring the real coordinator's one-callback-per-request rule.
        delete consumerOf[requestId];
        emit RandomWordsFulfilled(requestId, words.length > 0 ? words[0] : 0);
        DecentralizedLottery(consumer).fulfillRandomWords(requestId, words);
    }
}
