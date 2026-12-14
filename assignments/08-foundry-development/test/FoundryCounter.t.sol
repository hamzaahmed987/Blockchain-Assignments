// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {FoundryCounter} from "../src/FoundryCounter.sol";

/// @title FoundryCounterTest
/// @notice Tests for FoundryCounter, demonstrating the Foundry testing style
///         taught in Assignment 8.
/// @dev Every test function name starts with `test`, which is how `forge test`
///      discovers it. `setUp` runs before each test, so every test starts
///      from a freshly deployed counter at zero and cannot leak state into
///      the next one. The suite covers successful calls, a call that must
///      revert (decrementing at zero), event emission, and a longer
///      set/increment/decrement sequence.
contract FoundryCounterTest is TestBase {
    /// @dev Re-declared so tests can emit the expected event for comparison.
    event NumberChanged(uint256 newValue);

    FoundryCounter internal counter;

    /// @notice Deploys a fresh counter before every test.
    function setUp() public {
        counter = new FoundryCounter();
    }

    /// @notice A newly deployed counter starts at zero.
    function test_StartsAtZero() public view {
        assertEq(counter.number(), 0);
    }

    /// @notice Incrementing raises the value by exactly one each time.
    function test_Increment() public {
        counter.increment();
        assertEq(counter.number(), 1);

        counter.increment();
        assertEq(counter.number(), 2);
    }

    /// @notice Decrementing lowers the value by exactly one.
    function test_Decrement() public {
        counter.setNumber(5);
        counter.decrement();
        assertEq(counter.number(), 4);
    }

    /// @notice setNumber stores the exact value it is given.
    function test_SetNumber() public {
        counter.setNumber(42);
        assertEq(counter.number(), 42);

        // Setting zero is allowed; only decrementing below zero is not.
        counter.setNumber(0);
        assertEq(counter.number(), 0);
    }

    /// @notice Decrementing at zero must revert with CounterAtZero, and the
    ///         value must remain zero afterwards.
    /// @dev `vm.expectRevert` tells Foundry that the next call is expected to
    ///      fail; the test passes only if it reverts with exactly this error.
    function test_DecrementAtZeroReverts() public {
        assertEq(counter.number(), 0);

        vm.expectRevert(FoundryCounter.CounterAtZero.selector);
        counter.decrement();

        assertEq(counter.number(), 0);
    }

    /// @notice Every state change emits NumberChanged with the new value.
    function test_EmitsNumberChanged() public {
        vm.expectEmit(false, false, false, true, address(counter));
        emit NumberChanged(1);
        counter.increment();

        vm.expectEmit(false, false, false, true, address(counter));
        emit NumberChanged(10);
        counter.setNumber(10);

        vm.expectEmit(false, false, false, true, address(counter));
        emit NumberChanged(9);
        counter.decrement();
    }

    /// @notice A realistic sequence: set, increment twice, decrement once,
    ///         and confirm the arithmetic lands on the expected value.
    function test_SetIncrementDecrementSequence() public {
        counter.setNumber(10); // 10
        counter.increment(); // 11
        counter.increment(); // 12
        counter.decrement(); // 11
        assertEq(counter.number(), 11);

        // Drive it back down to zero, then prove one more step reverts.
        counter.setNumber(1);
        counter.decrement(); // 0
        assertEq(counter.number(), 0);

        vm.expectRevert(FoundryCounter.CounterAtZero.selector);
        counter.decrement();
    }
}
