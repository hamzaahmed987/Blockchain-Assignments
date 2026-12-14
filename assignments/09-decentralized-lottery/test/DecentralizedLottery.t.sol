// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {TestUsdc} from "../src/TestUsdc.sol";
import {DecentralizedLottery} from "../src/DecentralizedLottery.sol";
import {MockVrfCoordinator} from "../src/MockVrfCoordinator.sol";

/// @title DecentralizedLotteryTest
/// @notice End-to-end tests for the lottery: entry in test USDC, the
///         Automation upkeep conditions, the VRF request/fulfil cycle with
///         the mock coordinator, prize payout, and the next round opening.
contract DecentralizedLotteryTest is TestBase {
    uint256 internal constant ENTRY_FEE = 10_000_000; // 10 USDC (6 decimals)
    uint256 internal constant INTERVAL = 3600; // 1 hour
    uint256 internal constant STARTING_BALANCE = 100_000_000; // 100 USDC
    uint256 internal constant SUBSCRIPTION_ID = 42;
    bytes32 internal constant KEY_HASH = bytes32(uint256(0xabc123));

    TestUsdc internal usdc;
    MockVrfCoordinator internal coordinator;
    DecentralizedLottery internal lottery;

    address internal player1 = address(0xA11CE);
    address internal player2 = address(0xB0B);
    address internal player3 = address(0xCAFE);
    address internal outsider = address(0xDEAD);

    /// @notice Deploys the token, mock coordinator and lottery, then funds
    ///         each player with 100 tUSDC from the public faucet mint.
    function setUp() public {
        usdc = new TestUsdc();
        coordinator = new MockVrfCoordinator();
        lottery = new DecentralizedLottery(
            address(usdc), address(coordinator), SUBSCRIPTION_ID, KEY_HASH, ENTRY_FEE, INTERVAL
        );
        _fund(player1);
        _fund(player2);
        _fund(player3);
    }

    /// @dev Mints the starting balance to `player` via the faucet.
    function _fund(address player) internal {
        vm.prank(player);
        usdc.mint(STARTING_BALANCE);
    }

    /// @dev Approves the lottery and enters `player` once.
    function _enter(address player) internal {
        vm.startPrank(player);
        usdc.approve(address(lottery), ENTRY_FEE);
        lottery.enterLottery();
        vm.stopPrank();
    }

    /// @dev Enters two players, warps past the interval and triggers the draw.
    function _enterAndDraw() internal {
        _enter(player1);
        _enter(player2);
        vm.warp(block.timestamp + INTERVAL + 1);
        lottery.performUpkeep("");
    }

    /// @notice A player who approves the fee can enter; the fee moves into
    ///         the prize pool and the player is recorded.
    function testEnterLotteryWithUsdc() public {
        _enter(player1);
        assertEq(lottery.getPlayerCount(), 1);
        assertEq(lottery.getPlayer(0), player1);
        assertEq(usdc.balanceOf(address(lottery)), ENTRY_FEE);
        assertEq(usdc.balanceOf(player1), STARTING_BALANCE - ENTRY_FEE);
        assertEq(lottery.getPrizePool(), ENTRY_FEE);
    }

    /// @notice Entering twice buys two tickets: two slots in the array.
    function testEnterTwiceBuysTwoTickets() public {
        vm.startPrank(player1);
        usdc.approve(address(lottery), ENTRY_FEE * 2);
        lottery.enterLottery();
        lottery.enterLottery();
        vm.stopPrank();
        assertEq(lottery.getPlayerCount(), 2);
        assertEq(usdc.balanceOf(address(lottery)), ENTRY_FEE * 2);
    }

    /// @notice Without an approval the fee cannot be pulled, so entry reverts
    ///         and no player is recorded.
    function testEnterWithoutApprovalReverts() public {
        vm.prank(player1);
        vm.expectRevert();
        lottery.enterLottery();
        assertEq(lottery.getPlayerCount(), 0);
    }

    /// @notice Approving less than the entry fee is not enough to enter.
    function testEnterWithInsufficientApprovalReverts() public {
        vm.startPrank(player1);
        usdc.approve(address(lottery), ENTRY_FEE - 1);
        vm.expectRevert();
        lottery.enterLottery();
        vm.stopPrank();
        assertEq(lottery.getPlayerCount(), 0);
    }

    /// @notice Before the interval passes, no upkeep is needed even with
    ///         players entered.
    function testCheckUpkeepFalseBeforeInterval() public {
        _enter(player1);
        (bool upkeepNeeded,) = lottery.checkUpkeep("");
        assertFalse(upkeepNeeded);
    }

    /// @notice After the interval, an empty round still needs no upkeep:
    ///         there is nobody to draw a winner from.
    function testCheckUpkeepFalseWithNoPlayers() public {
        vm.warp(block.timestamp + INTERVAL + 1);
        (bool upkeepNeeded,) = lottery.checkUpkeep("");
        assertFalse(upkeepNeeded);
    }

    /// @notice Interval passed plus at least one player means upkeep is due.
    function testCheckUpkeepTrueAfterIntervalWithPlayers() public {
        _enter(player1);
        vm.warp(block.timestamp + INTERVAL + 1);
        (bool upkeepNeeded,) = lottery.checkUpkeep("");
        assertTrue(upkeepNeeded);
    }

    /// @notice Calling performUpkeep early reverts with the diagnostic error.
    function testPerformUpkeepRevertsWhenNotNeeded() public {
        _enter(player1);
        vm.expectRevert();
        lottery.performUpkeep("");
    }

    /// @notice performUpkeep requests randomness from the coordinator and
    ///         locks the round: state becomes CALCULATING and new entries
    ///         revert while the draw is in flight.
    function testPerformUpkeepRequestsRandomnessAndLocksEntries() public {
        _enterAndDraw();
        assertEq(coordinator.requestCount(), 1);
        assertEq(coordinator.consumerOf(1), address(lottery));
        assertEq(coordinator.subscriptionOf(1), SUBSCRIPTION_ID);
        assertEq(uint256(lottery.getLotteryState()), uint256(DecentralizedLottery.LotteryState.CALCULATING));
        // Entries are locked until the winner is picked.
        vm.startPrank(player3);
        usdc.approve(address(lottery), ENTRY_FEE);
        vm.expectRevert(DecentralizedLottery.DecentralizedLottery__LotteryNotOpen.selector);
        lottery.enterLottery();
        vm.stopPrank();
    }

    /// @notice The full draw: the mock fulfils with word 1, so index
    ///         1 % 2 = 1 makes player2 the winner of the entire pool.
    function testWinnerReceivesFullPrize() public {
        _enterAndDraw();
        uint256 player2Before = usdc.balanceOf(player2);

        coordinator.fulfillRandomWords(1, 1);

        assertEq(lottery.getRecentWinner(), player2);
        assertEq(usdc.balanceOf(player2), player2Before + ENTRY_FEE * 2);
        assertEq(usdc.balanceOf(address(lottery)), 0);
    }

    /// @notice Word 0 selects the first player, confirming the modulo index.
    function testWordZeroPicksFirstPlayer() public {
        _enter(player1);
        _enter(player2);
        _enter(player3);
        vm.warp(block.timestamp + INTERVAL + 1);
        lottery.performUpkeep("");
        coordinator.fulfillRandomWords(1, 0);
        assertEq(lottery.getRecentWinner(), player1);
        assertEq(usdc.balanceOf(player1), STARTING_BALANCE - ENTRY_FEE + ENTRY_FEE * 3);
    }

    /// @notice After a draw the next round is open immediately: players are
    ///         cleared, the round number advanced, the clock restarted, and
    ///         a new entry succeeds.
    function testNextRoundOpensAfterDraw() public {
        _enterAndDraw();
        uint256 drawTime = block.timestamp;
        coordinator.fulfillRandomWords(1, 0);

        assertEq(lottery.getPlayerCount(), 0);
        assertEq(lottery.getRoundNumber(), 2);
        assertEq(lottery.getLastTimeStamp(), drawTime);
        assertEq(uint256(lottery.getLotteryState()), uint256(DecentralizedLottery.LotteryState.OPEN));

        // The new round accepts entries and needs a fresh interval to draw.
        _enter(player3);
        assertEq(lottery.getPlayerCount(), 1);
        (bool upkeepNeeded,) = lottery.checkUpkeep("");
        assertFalse(upkeepNeeded);
    }

    /// @notice Only the coordinator may deliver randomness. An outsider
    ///         calling fulfillRandomWords directly — the obvious way to fake
    ///         a win — reverts.
    function testNonCoordinatorFulfillReverts() public {
        _enterAndDraw();
        uint256[] memory words = new uint256[](1);
        words[0] = 0;
        vm.prank(outsider);
        vm.expectRevert(DecentralizedLottery.DecentralizedLottery__OnlyCoordinator.selector);
        lottery.fulfillRandomWords(1, words);
    }

    /// @notice The EnteredLottery and WinnerPicked events fire with the
    ///         player, prize and round number for off-chain indexers.
    function testEventsAreEmitted() public {
        vm.startPrank(player1);
        usdc.approve(address(lottery), ENTRY_FEE);
        vm.expectEmit(true, true, false, false, address(lottery));
        emit DecentralizedLottery.EnteredLottery(player1, 1);
        lottery.enterLottery();
        vm.stopPrank();

        vm.warp(block.timestamp + INTERVAL + 1);
        lottery.performUpkeep("");
        vm.expectEmit(true, true, false, true, address(lottery));
        emit DecentralizedLottery.WinnerPicked(player1, ENTRY_FEE, 1);
        coordinator.fulfillRandomWords(1, 7);
    }
}
