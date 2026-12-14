// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title Vm
/// @notice The small set of Foundry cheatcodes used by the tests in this repository.
/// @dev Foundry exposes cheatcodes through a special address. Declaring the
///      interface here keeps every assignment self-contained: the project
///      needs no external Solidity library to compile or run its tests.
interface Vm {
    /// @notice Makes the next call appear to come from `msgSender`.
    function prank(address msgSender) external;

    /// @notice Makes every following call appear to come from `msgSender`
    ///         until {stopPrank} is called.
    function startPrank(address msgSender) external;

    /// @notice Ends an active {startPrank} session.
    function stopPrank() external;

    /// @notice Sets the ETH balance of `account` to `newBalance`.
    function deal(address account, uint256 newBalance) external;

    /// @notice Sets `block.timestamp` to `newTimestamp`.
    function warp(uint256 newTimestamp) external;

    /// @notice Sets `block.number` to `newHeight`.
    function roll(uint256 newHeight) external;

    /// @notice Expects the next call to revert for any reason.
    function expectRevert() external;

    /// @notice Expects the next call to revert with a specific error selector.
    function expectRevert(bytes4 revertData) external;

    /// @notice Expects the next call to revert with specific revert data.
    function expectRevert(bytes calldata revertData) external;

    /// @notice Expects the next call to emit an event matching the next
    ///         event emitted by the test itself. The booleans select which
    ///         topics and whether the data must match.
    function expectEmit(bool checkTopic1, bool checkTopic2, bool checkTopic3, bool checkData) external;

    /// @notice Same as above, and also checks the emitting contract address.
    function expectEmit(bool checkTopic1, bool checkTopic2, bool checkTopic3, bool checkData, address emitter) external;

    /// @notice Signs `digest` with `privateKey`, exactly as a wallet would.
    function sign(uint256 privateKey, bytes32 digest) external pure returns (uint8 v, bytes32 r, bytes32 s);

    /// @notice Derives the address that belongs to `privateKey`.
    function addr(uint256 privateKey) external pure returns (address);

    /// @notice Gives `account` a readable label in test traces.
    function label(address account, string calldata newLabel) external;
}

/// @title TestBase
/// @notice Assertion helpers shared by every assignment test in this repo.
/// @dev A failed assertion reverts with a descriptive message, which Foundry
///      reports as a failed test together with the values that differed.
abstract contract TestBase {
    /// @notice The Foundry cheatcode contract.
    Vm internal constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    /// @notice Fails the test immediately with `message`.
    function fail(string memory message) internal pure {
        revert(message);
    }

    /// @notice Asserts that `condition` is true.
    function assertTrue(bool condition) internal pure {
        if (!condition) revert("assertTrue failed");
    }

    /// @notice Asserts that `condition` is true, with a custom message.
    function assertTrue(bool condition, string memory message) internal pure {
        if (!condition) revert(message);
    }

    /// @notice Asserts that `condition` is false.
    function assertFalse(bool condition) internal pure {
        if (condition) revert("assertFalse failed");
    }

    /// @notice Asserts that `condition` is false, with a custom message.
    function assertFalse(bool condition, string memory message) internal pure {
        if (condition) revert(message);
    }

    /// @notice Asserts that two unsigned integers are equal.
    function assertEq(uint256 actual, uint256 expected) internal pure {
        if (actual != expected) {
            revert(string.concat("assertEq failed: ", _toString(actual), " != ", _toString(expected)));
        }
    }

    /// @notice Asserts that two addresses are equal.
    function assertEq(address actual, address expected) internal pure {
        if (actual != expected) revert("assertEq failed: addresses differ");
    }

    /// @notice Asserts that two booleans are equal.
    function assertEq(bool actual, bool expected) internal pure {
        if (actual != expected) revert("assertEq failed: booleans differ");
    }

    /// @notice Asserts that two bytes32 values are equal.
    function assertEq(bytes32 actual, bytes32 expected) internal pure {
        if (actual != expected) revert("assertEq failed: bytes32 values differ");
    }

    /// @notice Asserts that two strings are equal.
    function assertEq(string memory actual, string memory expected) internal pure {
        if (keccak256(bytes(actual)) != keccak256(bytes(expected))) {
            revert("assertEq failed: strings differ");
        }
    }

    /// @notice Asserts that `actual` is greater than `expected`.
    function assertGt(uint256 actual, uint256 expected) internal pure {
        if (actual <= expected) revert("assertGt failed");
    }

    /// @notice Asserts that `actual` is greater than or equal to `expected`.
    function assertGe(uint256 actual, uint256 expected) internal pure {
        if (actual < expected) revert("assertGe failed");
    }

    /// @notice Asserts that `actual` is less than `expected`.
    function assertLt(uint256 actual, uint256 expected) internal pure {
        if (actual >= expected) revert("assertLt failed");
    }

    /// @notice Asserts that `actual` is less than or equal to `expected`.
    function assertLe(uint256 actual, uint256 expected) internal pure {
        if (actual > expected) revert("assertLe failed");
    }

    /// @dev Converts an unsigned integer to its decimal string form so that
    ///      assertion failures can print the values involved.
    function _toString(uint256 value) private pure returns (string memory) {
        if (value == 0) return "0";
        uint256 digits;
        uint256 temp = value;
        while (temp != 0) {
            digits++;
            temp /= 10;
        }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits--;
            buffer[digits] = bytes1(uint8(48 + (value % 10)));
            value /= 10;
        }
        return string(buffer);
    }
}
