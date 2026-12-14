// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {SimpleStorage} from "../src/SimpleStorage.sol";

/// @title SimpleStorageTest
/// @notice Tests for {SimpleStorage}: initial state, updates, the
///         {SimpleStorage.ValueChanged} event, and read-only access.
contract SimpleStorageTest is TestBase {
    /// @dev Mirror of the contract event so `vm.expectEmit` can compare the
    ///      log the test emits against the log the contract emits.
    event ValueChanged(uint256 oldValue, uint256 newValue, address indexed updatedBy);

    SimpleStorage internal simpleStorage;
    address internal alice = address(0xA11CE);

    /// @notice Deploys a fresh contract before every test.
    /// @dev Foundry runs `setUp` before each test function, so tests stay
    ///      independent and order does not matter.
    function setUp() public {
        simpleStorage = new SimpleStorage(42);
        vm.label(alice, "alice");
    }

    /// @notice The constructor value is the first value read back.
    function testInitialValueIsStored() public view {
        assertEq(simpleStorage.getValue(), 42);
    }

    /// @notice A different constructor argument gives a different start value.
    function testConstructorSetsGivenValue() public {
        SimpleStorage other = new SimpleStorage(7);
        assertEq(other.getValue(), 7);
    }

    /// @notice Updating replaces the stored value.
    function testSetValueUpdatesStoredValue() public {
        simpleStorage.setValue(100);
        assertEq(simpleStorage.getValue(), 100);
    }

    /// @notice Several updates in a row keep only the latest value.
    function testRepeatedUpdatesKeepLatestValue() public {
        simpleStorage.setValue(1);
        simpleStorage.setValue(2);
        simpleStorage.setValue(3);
        assertEq(simpleStorage.getValue(), 3);
    }

    /// @notice Updating emits ValueChanged with old value, new value and caller.
    function testSetValueEmitsValueChanged() public {
        // Check topic 1 (the indexed updater) and the event data
        // (old and new values), and that this contract emitted it.
        vm.expectEmit(true, false, false, true, address(simpleStorage));
        emit ValueChanged(42, 100, alice);

        vm.prank(alice);
        simpleStorage.setValue(100);
    }

    /// @notice Reading the value never changes it, however often it is read.
    /// @dev This mirrors a real `eth_call`: a local read against current
    ///      state that writes nothing and costs no gas.
    function testReadingDoesNotChangeState() public view {
        assertEq(simpleStorage.getValue(), 42);
        assertEq(simpleStorage.getValue(), 42);
        assertEq(simpleStorage.getValue(), 42);
    }

    /// @notice Any account may update the value; there is no access control.
    function testAnyAccountCanUpdate() public {
        vm.prank(alice);
        simpleStorage.setValue(1234);
        assertEq(simpleStorage.getValue(), 1234);
    }
}
