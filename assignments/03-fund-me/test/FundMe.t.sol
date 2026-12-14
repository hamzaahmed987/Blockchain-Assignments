// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {FundMe} from "../src/FundMe.sol";

/// @title FundMeTest
/// @notice Tests for {FundMe}: funding records, the minimum contribution,
///         owner-only withdrawal with record reset, and plain transfers.
contract FundMeTest is TestBase {
    /// @dev Mirrors of the contract events for `vm.expectEmit` comparisons.
    event Funded(address indexed funder, uint256 amount);
    event Withdrawn(address indexed owner, uint256 amount);

    FundMe internal fundMe;
    address internal owner = address(0x0B1E);
    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    uint256 internal constant STARTING_BALANCE = 10 ether;
    uint256 internal constant SEND_VALUE = 0.1 ether;

    /// @notice Deploys FundMe from the owner account and funds the actors.
    function setUp() public {
        vm.prank(owner);
        fundMe = new FundMe();
        vm.deal(owner, STARTING_BALANCE);
        vm.deal(alice, STARTING_BALANCE);
        vm.deal(bob, STARTING_BALANCE);
        vm.label(owner, "owner");
        vm.label(alice, "alice");
        vm.label(bob, "bob");
    }

    /// @notice The deployer is recorded as the owner.
    function testOwnerIsDeployer() public view {
        assertEq(fundMe.getOwner(), owner);
    }

    /// @notice Funding records the amount against the funder.
    function testFundRecordsAmount() public {
        vm.prank(alice);
        fundMe.fund{value: SEND_VALUE}();

        assertEq(fundMe.getAddressToAmountFunded(alice), SEND_VALUE);
        assertEq(address(fundMe).balance, SEND_VALUE);
        assertEq(fundMe.getFunder(0), alice);
    }

    /// @notice Funding emits the Funded event with funder and amount.
    function testFundEmitsFunded() public {
        vm.expectEmit(true, false, false, true, address(fundMe));
        emit Funded(alice, SEND_VALUE);

        vm.prank(alice);
        fundMe.fund{value: SEND_VALUE}();
    }

    /// @notice Contributions below the minimum revert with the custom error.
    function testFundBelowMinimumReverts() public {
        uint256 tooLittle = fundMe.MINIMUM_CONTRIBUTION() - 1;
        vm.expectRevert(
            abi.encodeWithSelector(
                FundMe.FundMe__BelowMinimumContribution.selector, tooLittle, fundMe.MINIMUM_CONTRIBUTION()
            )
        );
        vm.prank(alice);
        fundMe.fund{value: tooLittle}();
    }

    /// @notice Funding with no ETH at all reverts as below the minimum.
    function testFundWithZeroReverts() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                FundMe.FundMe__BelowMinimumContribution.selector, uint256(0), fundMe.MINIMUM_CONTRIBUTION()
            )
        );
        vm.prank(alice);
        fundMe.fund{value: 0}();
    }

    /// @notice Exactly the minimum contribution is accepted.
    function testFundExactMinimumSucceeds() public {
        uint256 minimum = fundMe.MINIMUM_CONTRIBUTION();
        vm.prank(alice);
        fundMe.fund{value: minimum}();
        assertEq(fundMe.getAddressToAmountFunded(alice), minimum);
    }

    /// @notice Repeat contributions add up without duplicating the funder.
    function testRepeatFundingAccumulatesWithoutDuplicate() public {
        vm.startPrank(alice);
        fundMe.fund{value: SEND_VALUE}();
        fundMe.fund{value: SEND_VALUE}();
        vm.stopPrank();

        assertEq(fundMe.getAddressToAmountFunded(alice), SEND_VALUE * 2);
        assertEq(fundMe.getFundersCount(), 1);
    }

    /// @notice Several funders are each recorded once, in order.
    function testMultipleFundersAreRecorded() public {
        vm.prank(alice);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(bob);
        fundMe.fund{value: SEND_VALUE * 2}();

        assertEq(fundMe.getFundersCount(), 2);
        assertEq(fundMe.getFunder(0), alice);
        assertEq(fundMe.getFunder(1), bob);
        assertEq(fundMe.getAddressToAmountFunded(bob), SEND_VALUE * 2);
        assertEq(address(fundMe).balance, SEND_VALUE * 3);
    }

    /// @notice Only the owner can withdraw.
    function testNonOwnerWithdrawReverts() public {
        vm.prank(alice);
        fundMe.fund{value: SEND_VALUE}();

        vm.expectRevert(abi.encodeWithSelector(FundMe.FundMe__NotOwner.selector, alice));
        vm.prank(alice);
        fundMe.withdraw();
    }

    /// @notice The owner withdraws the full balance and records are reset.
    function testOwnerWithdrawsFullBalanceAndResetsRecords() public {
        vm.prank(alice);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(bob);
        fundMe.fund{value: SEND_VALUE * 2}();

        uint256 ownerBalanceBefore = owner.balance;
        uint256 contractBalance = address(fundMe).balance;

        vm.expectEmit(true, false, false, true, address(fundMe));
        emit Withdrawn(owner, contractBalance);

        vm.prank(owner);
        fundMe.withdraw();

        assertEq(address(fundMe).balance, 0);
        assertEq(owner.balance, ownerBalanceBefore + contractBalance);
        assertEq(fundMe.getAddressToAmountFunded(alice), 0);
        assertEq(fundMe.getAddressToAmountFunded(bob), 0);
        assertEq(fundMe.getFundersCount(), 0);
    }

    /// @notice A new funding round works cleanly after a withdrawal.
    function testFundingWorksAgainAfterWithdraw() public {
        vm.prank(alice);
        fundMe.fund{value: SEND_VALUE}();
        vm.prank(owner);
        fundMe.withdraw();

        vm.prank(alice);
        fundMe.fund{value: SEND_VALUE}();
        assertEq(fundMe.getAddressToAmountFunded(alice), SEND_VALUE);
        assertEq(fundMe.getFundersCount(), 1);
        assertEq(fundMe.getFunder(0), alice);
    }

    /// @notice A plain ETH transfer (empty calldata) funds via `receive`.
    function testPlainTransferFunds() public {
        vm.prank(alice);
        (bool success,) = address(fundMe).call{value: SEND_VALUE}("");

        assertTrue(success);
        assertEq(fundMe.getAddressToAmountFunded(alice), SEND_VALUE);
    }

    /// @notice A transfer with unknown calldata funds via `fallback`.
    function testTransferWithUnknownCalldataFunds() public {
        vm.prank(alice);
        (bool success,) = address(fundMe).call{value: SEND_VALUE}(hex"deadbeef");

        assertTrue(success);
        assertEq(fundMe.getAddressToAmountFunded(alice), SEND_VALUE);
    }

    /// @notice A plain transfer below the minimum reverts like `fund` does.
    function testPlainTransferBelowMinimumReverts() public {
        vm.prank(alice);
        (bool success,) = address(fundMe).call{value: 1 wei}("");

        assertFalse(success);
        assertEq(address(fundMe).balance, 0);
    }
}
