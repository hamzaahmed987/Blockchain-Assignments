// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title ILotteryUsdc
/// @notice The slice of the ERC-20 interface the lottery needs.
/// @dev Declaring a minimal local interface means the lottery works with the
///      {TestUsdc} faucet token locally and with the real testnet USDC
///      contract in production, without importing a full token implementation.
interface ILotteryUsdc {
    /// @notice Pulls `amount` tokens from `from` to `to` using allowance.
    function transferFrom(address from, address to, uint256 amount) external returns (bool);

    /// @notice Sends `amount` of the caller's tokens to `to`.
    function transfer(address to, uint256 amount) external returns (bool);

    /// @notice Returns the token balance of `account`.
    function balanceOf(address account) external view returns (uint256);
}

/// @title IVrfCoordinator
/// @notice Chainlink VRF v2.5 coordinator interface, declared locally.
/// @dev VRF (Verifiable Random Function) delivers randomness together with a
///      cryptographic proof, so neither players nor the contract owner can
///      predict or bias the winning index. The request is a struct in
///      v2.5: `keyHash` selects the gas lane, `subId` is the funded
///      subscription that pays for fulfilment, `requestConfirmations` is how
///      many blocks the oracle waits before answering, `callbackGasLimit`
///      caps the gas of the callback, `numWords` is how many random words
///      are requested, and `extraArgs` carries options such as paying in
///      native token instead of LINK.
interface IVrfCoordinator {
    /// @notice Parameters of one randomness request.
    struct RandomWordsRequest {
        bytes32 keyHash;
        uint256 subId;
        uint16 requestConfirmations;
        uint32 callbackGasLimit;
        uint32 numWords;
        bytes extraArgs;
    }

    /// @notice Requests random words; returns the request id used to match
    ///         the later callback to this request.
    function requestRandomWords(RandomWordsRequest calldata request) external returns (uint256 requestId);
}

/// @title DecentralizedLottery
/// @notice A repeating lottery: players pay an entry fee in test USDC,
///         Chainlink Automation notices when the round interval has passed,
///         Chainlink VRF supplies provably fair randomness, and the winner
///         receives the whole prize pool. The next round then opens itself.
/// @dev The round is a two-state machine. In OPEN, entries are accepted. When
///      {performUpkeep} fires, the state flips to CALCULATING, which locks
///      entries while the VRF request is in flight — this matters because a
///      player who could enter after seeing the request could otherwise
///      dilute or time the draw. Only the coordinator may call
///      {fulfillRandomWords}, which pays the winner and resets the round.
contract DecentralizedLottery {
    /// @notice Lifecycle of one lottery round.
    enum LotteryState {
        OPEN, // Accepting entries.
        CALCULATING // Draw requested; entries locked until VRF answers.
    }

    /// @notice Blocks the VRF oracle waits before answering. More
    ///         confirmations make it more expensive for a block producer to
    ///         re-order the request into a different block.
    uint16 public constant REQUEST_CONFIRMATIONS = 3;

    /// @notice Gas forwarded to the {fulfillRandomWords} callback. Sized to
    ///         cover clearing the players array and one ERC-20 transfer.
    uint32 public constant CALLBACK_GAS_LIMIT = 500_000;

    /// @notice Random words requested per draw; one word picks one winner.
    uint32 public constant NUM_WORDS = 1;

    /// @notice The USDC token entry fees are paid in and prizes paid out in.
    ILotteryUsdc public immutable i_usdc;

    /// @notice The Chainlink VRF coordinator allowed to deliver randomness.
    IVrfCoordinator public immutable i_vrfCoordinator;

    /// @notice VRF subscription id that pays for each fulfilment.
    uint256 public immutable i_subscriptionId;

    /// @notice VRF gas lane (key hash) chosen for the network.
    bytes32 public immutable i_keyHash;

    /// @notice Entry fee in USDC base units (10 USDC = 10_000_000).
    uint256 public immutable i_entryFee;

    /// @notice Seconds a round stays open before a draw may be triggered.
    uint256 public immutable i_interval;

    /// @notice Entries in the current round, one slot per paid entry fee.
    /// @dev The same address may appear several times: paying twice buys two
    ///      chances, exactly like buying two raffle tickets.
    address[] private s_players;

    /// @notice Winner of the most recently completed round.
    address private s_recentWinner;

    /// @notice Current round state.
    LotteryState private s_lotteryState;

    /// @notice Timestamp at which the current round opened.
    uint256 private s_lastTimeStamp;

    /// @notice Number of the current round, starting at 1.
    uint256 private s_roundNumber;

    /// @notice Id of the VRF request currently in flight (0 when none).
    uint256 private s_pendingRequestId;

    /// @notice Emitted when a player pays the fee and joins the round.
    event EnteredLottery(address indexed player, uint256 indexed roundNumber);

    /// @notice Emitted when a draw is requested from the VRF coordinator.
    event RequestedRandomWords(uint256 indexed requestId, uint256 indexed roundNumber);

    /// @notice Emitted when a winner is picked and paid the full prize pool.
    event WinnerPicked(address indexed winner, uint256 prize, uint256 indexed roundNumber);

    /// @notice Entry was attempted while the draw was being calculated.
    error DecentralizedLottery__LotteryNotOpen();

    /// @notice The USDC transfer for the entry fee or prize returned false.
    error DecentralizedLottery__TransferFailed();

    /// @notice {performUpkeep} was called before its conditions were met.
    error DecentralizedLottery__UpkeepNotNeeded(uint256 balance, uint256 playerCount, uint256 lotteryState);

    /// @notice {fulfillRandomWords} was called by someone other than the
    ///         VRF coordinator — the guard that stops anyone from simply
    ///         declaring themselves the winner with a chosen "random" word.
    error DecentralizedLottery__OnlyCoordinator();

    /// @notice A constructor argument was the zero address or zero value.
    error DecentralizedLottery__InvalidConfiguration();

    /// @notice Configures the lottery and opens round 1 immediately.
    /// @param usdc Address of the USDC token (test faucet token or testnet USDC).
    /// @param vrfCoordinator Address of the network's VRF v2.5 coordinator.
    /// @param subscriptionId Funded VRF subscription id; this contract must
    ///        be added as a consumer of that subscription.
    /// @param keyHash Gas lane key hash for the network.
    /// @param entryFee Entry fee in USDC base units (6 decimals).
    /// @param interval Seconds each round stays open.
    constructor(
        address usdc,
        address vrfCoordinator,
        uint256 subscriptionId,
        bytes32 keyHash,
        uint256 entryFee,
        uint256 interval
    ) {
        if (usdc == address(0) || vrfCoordinator == address(0) || entryFee == 0 || interval == 0) {
            revert DecentralizedLottery__InvalidConfiguration();
        }
        i_usdc = ILotteryUsdc(usdc);
        i_vrfCoordinator = IVrfCoordinator(vrfCoordinator);
        i_subscriptionId = subscriptionId;
        i_keyHash = keyHash;
        i_entryFee = entryFee;
        i_interval = interval;
        s_lotteryState = LotteryState.OPEN;
        s_lastTimeStamp = block.timestamp;
        s_roundNumber = 1;
    }

    /// @notice Enters the caller into the current round.
    /// @dev The player must first `approve` this contract for at least the
    ///      entry fee on the USDC token; the fee is then pulled with
    ///      `transferFrom`. Pulling (rather than asking players to transfer
    ///      and hoping) guarantees the entry and the payment happen together
    ///      in one transaction — nobody can be entered without paying.
    function enterLottery() external {
        if (s_lotteryState != LotteryState.OPEN) {
            revert DecentralizedLottery__LotteryNotOpen();
        }
        bool success = i_usdc.transferFrom(msg.sender, address(this), i_entryFee);
        if (!success) revert DecentralizedLottery__TransferFailed();
        s_players.push(msg.sender);
        emit EnteredLottery(msg.sender, s_roundNumber);
    }

    /// @notice Chainlink Automation check: is a draw due?
    /// @dev Automation nodes call this off-chain (it costs no gas) on every
    ///      block. All four conditions must hold: the interval has elapsed,
    ///      the round is still OPEN, at least one player entered, and the
    ///      contract actually holds a prize. Returning `false` for an empty
    ///      round is what stops the lottery from paying VRF fees to draw a
    ///      winner from nobody.
    /// @return upkeepNeeded True when {performUpkeep} should be called.
    /// @return performData Data forwarded to {performUpkeep}; unused here,
    ///         so empty bytes are returned.
    function checkUpkeep(
        bytes calldata /* checkData */
    )
        external
        view
        returns (bool upkeepNeeded, bytes memory performData)
    {
        bool timePassed = (block.timestamp - s_lastTimeStamp) >= i_interval;
        bool isOpen = s_lotteryState == LotteryState.OPEN;
        bool hasPlayers = s_players.length > 0;
        bool hasBalance = i_usdc.balanceOf(address(this)) > 0;
        upkeepNeeded = timePassed && isOpen && hasPlayers && hasBalance;
        performData = "";
    }

    /// @notice Starts the draw: locks entries and requests VRF randomness.
    /// @dev Called by the Chainlink Automation network, but deliberately
    ///      callable by anyone — the conditions are re-checked on-chain, so
    ///      a manual call can only ever trigger a draw that was already due.
    ///      Re-checking matters because state may have changed between the
    ///      off-chain {checkUpkeep} simulation and this transaction landing.
    function performUpkeep(
        bytes calldata /* performData */
    )
        external
    {
        (bool upkeepNeeded,) = this.checkUpkeep("");
        if (!upkeepNeeded) {
            revert DecentralizedLottery__UpkeepNotNeeded(
                i_usdc.balanceOf(address(this)), s_players.length, uint256(s_lotteryState)
            );
        }
        // Lock the round BEFORE the external request, so no entry can slip
        // in while randomness is being generated.
        s_lotteryState = LotteryState.CALCULATING;
        uint256 requestId = i_vrfCoordinator.requestRandomWords(
            IVrfCoordinator.RandomWordsRequest({
                keyHash: i_keyHash,
                subId: i_subscriptionId,
                requestConfirmations: REQUEST_CONFIRMATIONS,
                callbackGasLimit: CALLBACK_GAS_LIMIT,
                numWords: NUM_WORDS,
                // Empty extraArgs: fulfilment is paid from the subscription's
                // LINK balance, the standard VRF v2.5 setup.
                extraArgs: ""
            })
        );
        s_pendingRequestId = requestId;
        emit RequestedRandomWords(requestId, s_roundNumber);
    }

    /// @notice VRF callback: picks the winner and pays the full prize pool.
    /// @dev Only the coordinator may call this; that single check is the
    ///      fairness guarantee, because the coordinator only calls back with
    ///      words whose VRF proof it has verified on-chain. The winning
    ///      index is `word % players.length`. All round state is reset
    ///      BEFORE the prize transfer (checks-effects-interactions), so even
    ///      a hostile token callback could not re-enter a half-finished
    ///      round; the next round is already open and empty.
    /// @param requestId Id of the request being fulfilled.
    /// @param randomWords The verified random words (one word here).
    function fulfillRandomWords(uint256 requestId, uint256[] calldata randomWords) external {
        if (msg.sender != address(i_vrfCoordinator)) {
            revert DecentralizedLottery__OnlyCoordinator();
        }
        uint256 indexOfWinner = randomWords[0] % s_players.length;
        address winner = s_players[indexOfWinner];
        uint256 prize = i_usdc.balanceOf(address(this));

        // Effects: close this round and open the next one first.
        s_recentWinner = winner;
        s_players = new address[](0);
        s_lastTimeStamp = block.timestamp;
        s_lotteryState = LotteryState.OPEN;
        uint256 completedRound = s_roundNumber;
        s_roundNumber = completedRound + 1;
        s_pendingRequestId = 0;
        emit WinnerPicked(winner, prize, completedRound);

        // Interaction last: pay the entire pool to the winner.
        bool success = i_usdc.transfer(winner, prize);
        if (!success) revert DecentralizedLottery__TransferFailed();
        // `requestId` is part of the VRF callback signature; the pending id
        // was already recorded in {performUpkeep} for off-chain tracking.
        requestId;
    }

    /// @notice Returns every entry in the current round, in entry order.
    /// @return The list of player addresses (duplicates = multiple tickets).
    function getPlayers() external view returns (address[] memory) {
        return s_players;
    }

    /// @notice Returns how many entries the current round has.
    /// @return Number of paid entries so far this round.
    function getPlayerCount() external view returns (uint256) {
        return s_players.length;
    }

    /// @notice Returns the player at position `index` in the current round.
    /// @param index Zero-based position in the players array.
    /// @return The player address at that position.
    function getPlayer(uint256 index) external view returns (address) {
        return s_players[index];
    }

    /// @notice Returns the winner of the most recently completed round.
    /// @return Winner address, or the zero address before the first draw.
    function getRecentWinner() external view returns (address) {
        return s_recentWinner;
    }

    /// @notice Returns the current round state (OPEN or CALCULATING).
    /// @return The current {LotteryState}.
    function getLotteryState() external view returns (LotteryState) {
        return s_lotteryState;
    }

    /// @notice Returns when the current round opened.
    /// @return Unix timestamp of the round start.
    function getLastTimeStamp() external view returns (uint256) {
        return s_lastTimeStamp;
    }

    /// @notice Returns the current round number, starting at 1.
    /// @return The round number entries are currently being taken for.
    function getRoundNumber() external view returns (uint256) {
        return s_roundNumber;
    }

    /// @notice Returns the entry fee in USDC base units.
    /// @return The fee one entry costs.
    function getEntryFee() external view returns (uint256) {
        return i_entryFee;
    }

    /// @notice Returns the round interval in seconds.
    /// @return Seconds a round stays open before a draw is due.
    function getInterval() external view returns (uint256) {
        return i_interval;
    }

    /// @notice Returns the prize pool currently held by the contract.
    /// @return USDC base units the next winner will receive.
    function getPrizePool() external view returns (uint256) {
        return i_usdc.balanceOf(address(this));
    }
}
