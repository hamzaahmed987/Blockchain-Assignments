// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {DelegateLogic} from "../src/DelegateLogic.sol";
import {DelegateCaller} from "../src/DelegateCaller.sol";

/// @title DelegatecallTest
/// @notice Tests for Assignment 15: `delegatecall`.
/// @dev The central assertion of this assignment: after the user calls
///      `A.delegateSetValue(42)`, A's storage holds 42 and the user's
///      address, while B's storage is still empty. The contrast test then
///      calls B directly and shows B's storage changing instead.
contract DelegatecallTest is TestBase {
    DelegateLogic internal logic; // Contract B: holds the code.
    DelegateCaller internal caller; // Contract A: holds the storage.
    address internal user;
    address internal otherUser;

    /// @notice Deploys B first, then A pointing at B, for every test.
    function setUp() public {
        logic = new DelegateLogic();
        caller = new DelegateCaller(address(logic));
        user = vm.addr(1);
        otherUser = vm.addr(2);
        vm.label(user, "user");
        vm.label(otherUser, "otherUser");
    }

    /// @notice The headline behaviour: delegatecall writes A's storage and
    ///         preserves the original caller as `msg.sender`.
    function testDelegatecallWritesCallerStorageAndPreservesSender() public {
        vm.prank(user);
        uint256 returned = caller.delegateSetValue(42);

        assertEq(returned, 42);
        // A's storage changed...
        assertEq(caller.value(), 42);
        // ...and A recorded the USER, not A's own address. With a plain
        // `call`, B would have seen A as msg.sender instead.
        assertEq(caller.lastSender(), user);
        assertTrue(caller.lastSender() != address(caller), "sender must be the user, not contract A");

        // B's own storage was never touched: only its code was borrowed.
        assertEq(logic.value(), 0);
        assertEq(logic.lastSender(), address(0));
    }

    /// @notice Contrast: calling B directly changes B's storage, with the
    ///         user as `msg.sender`, and leaves A untouched.
    function testDirectCallWritesLogicStorage() public {
        vm.prank(user);
        uint256 returned = logic.setValue(42);

        assertEq(returned, 42);
        assertEq(logic.value(), 42);
        assertEq(logic.lastSender(), user);

        assertEq(caller.value(), 0);
        assertEq(caller.lastSender(), address(0));
    }

    /// @notice Both paths can be used side by side without interfering:
    ///         each contract keeps its own value and sender.
    function testDelegateAndDirectCallsKeepSeparateState() public {
        vm.prank(user);
        caller.delegateSetValue(10);

        vm.prank(otherUser);
        logic.setValue(20);

        assertEq(caller.value(), 10);
        assertEq(caller.lastSender(), user);
        assertEq(logic.value(), 20);
        assertEq(logic.lastSender(), otherUser);
    }

    /// @notice A second delegatecall from a different user overwrites A's
    ///         value and sender; B remains untouched throughout.
    function testSecondDelegatecallOverwritesCallerState() public {
        vm.prank(user);
        caller.delegateSetValue(1);

        vm.prank(otherUser);
        caller.delegateSetValue(2);

        assertEq(caller.value(), 2);
        assertEq(caller.lastSender(), otherUser);
        assertEq(logic.value(), 0);
        assertEq(logic.lastSender(), address(0));
    }

    /// @notice The logic address stored in slot 2 survives delegatecalls,
    ///         because B's code only ever writes slots 0 and 1. This is the
    ///         storage-layout safety rule in action.
    function testLogicAddressSurvivesDelegatecall() public {
        vm.prank(user);
        caller.delegateSetValue(777);

        assertEq(caller.logic(), address(logic));
        assertEq(caller.value(), 777);
    }
}
