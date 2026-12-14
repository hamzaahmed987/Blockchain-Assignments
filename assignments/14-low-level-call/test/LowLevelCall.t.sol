// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {CallTarget} from "../src/CallTarget.sol";
import {CallCaller} from "../src/CallCaller.sol";

/// @title LowLevelCallTest
/// @notice Tests for Assignment 14: low-level `call`.
/// @dev Each test checks one observable consequence of `call`: whose storage
///      changed, who the target saw as `msg.sender`, what the success flag
///      and return data contained, and where the ETH ended up.
contract LowLevelCallTest is TestBase {
    /// @notice Mirror of {CallCaller.CallExecuted} for `expectEmit` checks.
    event CallExecuted(address indexed target, bool success, bytes returnData);

    CallTarget internal target;
    CallCaller internal caller;
    address internal user;

    /// @notice Deploys a fresh target (B) and caller (A) for every test.
    function setUp() public {
        target = new CallTarget();
        caller = new CallCaller();
        user = vm.addr(1);
        vm.label(user, "user");
        vm.deal(user, 10 ether);
    }

    /// @notice A's low-level call updates B's storage, and B sees A (the
    ///         calling contract) as `msg.sender`, not the end user.
    function testCallUpdatesTargetStorageAndLastCaller() public {
        vm.prank(user);
        (bool success, uint256 returned) = caller.callSetValue(address(target), 42);

        assertTrue(success, "call should succeed");
        assertEq(returned, 42);
        assertEq(target.value(), 42);
        // The key lesson: with `call`, msg.sender inside B is contract A.
        assertEq(target.lastCaller(), address(caller));
        assertTrue(target.lastCaller() != user, "target must not see the user as sender");
    }

    /// @notice The caller decodes the return data and records the outcome.
    function testCallDecodesReturnDataAndRecordsSuccess() public {
        (bool success, uint256 returned) = caller.callSetValue(address(target), 7);

        assertTrue(success, "call should succeed");
        assertEq(returned, 7);
        assertTrue(caller.lastSuccess(), "lastSuccess should be true");
        assertEq(caller.lastReturnedValue(), 7);
        assertEq(caller.lastTarget(), address(target));
    }

    /// @notice A successful call emits CallExecuted with success = true.
    function testCallEmitsCallExecuted() public {
        vm.expectEmit(true, false, false, true, address(caller));
        emit CallExecuted(address(target), true, abi.encode(uint256(99)));
        caller.callSetValue(address(target), 99);
    }

    /// @notice The strict variant returns the decoded value on success.
    function testCallSetValueOrRevertSucceeds() public {
        uint256 returned = caller.callSetValueOrRevert(address(target), 123);
        assertEq(returned, 123);
        assertEq(target.value(), 123);
        assertTrue(caller.lastSuccess(), "lastSuccess should be true");
    }

    /// @notice Calling the reverting function through plain `call` does not
    ///         revert A: it returns success = false and the revert data.
    function testRevertingCallReturnsSuccessFalse() public {
        (bool success, bytes memory returnData) = caller.callAlwaysReverts(address(target), 55);

        assertFalse(success, "success flag must be false");
        assertFalse(caller.lastSuccess(), "recorded success must be false");
        // The return data is the ABI-encoded custom error from B.
        bytes memory expected = abi.encodeWithSelector(CallTarget.CallTargetRejected.selector, uint256(55));
        assertEq(keccak256(returnData), keccak256(expected));
        // B's storage is untouched by the failed call.
        assertEq(target.value(), 0);
        assertEq(target.lastCaller(), address(0));
    }

    /// @notice The bubbling variant reverts with B's exact custom error.
    function testBubblingVariantRevertsWithTargetError() public {
        vm.expectRevert(abi.encodeWithSelector(CallTarget.CallTargetRejected.selector, uint256(55)));
        caller.callAlwaysRevertsOrRevert(address(target), 55);
    }

    /// @notice Forwarding ETH with call data moves the balance to B and
    ///         still stores the value.
    function testCallWithValueForwardsEtherAndStoresValue() public {
        uint256 targetBefore = address(target).balance;

        vm.prank(user);
        (bool success, uint256 returned) = caller.callWithValue{value: 1 ether}(address(target), 2024);

        assertTrue(success, "payable call should succeed");
        assertEq(returned, 2024);
        assertEq(target.value(), 2024);
        assertEq(target.lastCaller(), address(caller));
        assertEq(address(target).balance, targetBefore + 1 ether);
        // A forwarded everything it received, so it keeps nothing.
        assertEq(address(caller).balance, 0);
    }

    /// @notice Plain ETH sent with empty data lands in B via `receive()`.
    function testSendEtherTriggersReceive() public {
        vm.prank(user);
        bool success = caller.sendEther{value: 0.5 ether}(address(target));

        assertTrue(success, "plain ETH call should succeed");
        assertEq(address(target).balance, 0.5 ether);
        assertTrue(caller.lastSuccess(), "lastSuccess should be true");
    }

    /// @notice Repeated calls keep overwriting B's value and A's records,
    ///         exactly like repeated direct calls would.
    function testRepeatedCallsOverwriteValue() public {
        caller.callSetValue(address(target), 1);
        caller.callSetValue(address(target), 2);
        (bool success, uint256 returned) = caller.callSetValue(address(target), 3);

        assertTrue(success, "call should succeed");
        assertEq(returned, 3);
        assertEq(target.value(), 3);
        assertEq(caller.lastReturnedValue(), 3);
    }
}
