// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title DelegateCaller
/// @notice Contract "A" in this assignment: it borrows contract B's code with
///         `delegatecall` and runs it against its own storage.
/// @dev `delegatecall` is `call` with the execution context swapped:
///
///      - Code executed:        B's bytecode (same as `call`).
///      - Storage written:      A's storage (with `call` it would be B's).
///      - `msg.sender` seen:    the original external caller (`call` would
///                              show A's address instead).
///      - `msg.value` seen:     the value sent to A (`call` would show the
///                              value A chose to forward).
///      - Balance affected:     A's (no ETH moves to B at all).
///
///      Because B's code writes storage slots by number, A must mirror B's
///      storage layout exactly for every slot B touches. Here slot 0 is
///      `value` and slot 1 is `lastSender` in both contracts; A's extra
///      `logic` address sits safely afterwards in slot 2, where B's code
///      never writes.
contract DelegateCaller {
    /// @notice Thrown when the delegatecall into the logic contract fails.
    error DelegatecallFailed();

    /// @notice Emitted after a successful delegatecall.
    /// @param logic The logic contract whose code was executed.
    /// @param newValue The value now stored in this contract's slot 0.
    event DelegatecallExecuted(address indexed logic, uint256 newValue);

    /// @notice Storage slot 0 — must match `DelegateLogic.value`.
    uint256 public value;

    /// @notice Storage slot 1 — must match `DelegateLogic.lastSender`.
    address public lastSender;

    /// @notice Storage slot 2: the logic contract (B) whose code is borrowed.
    /// @dev Declared after the mirrored variables on purpose: B's code only
    ///      writes slots 0 and 1, so it can never overwrite this address.
    address public logic;

    /// @notice Records which logic contract to delegatecall into.
    /// @param logicAddress The deployed {DelegateLogic} contract.
    constructor(address logicAddress) {
        logic = logicAddress;
    }

    /// @notice Runs B's `setValue(uint256)` code against this contract's
    ///         storage, preserving the original caller as `msg.sender`.
    /// @dev After this call, `value` and `lastSender` here have changed and
    ///      `lastSender` is the external caller — while the logic contract's
    ///      own storage is completely untouched. That contrast with a plain
    ///      `call` is the whole point of the assignment, and it is also the
    ///      mechanism that makes upgradeable proxies possible.
    /// @param newValue The value to store in this contract's slot 0.
    /// @return returnedValue The value decoded from B's return data.
    function delegateSetValue(uint256 newValue) external returns (uint256 returnedValue) {
        // Encode the call exactly as with `call`; only the opcode differs.
        bytes memory payload = abi.encodeWithSignature("setValue(uint256)", newValue);

        // Like `call`, delegatecall reports failure through a success flag
        // instead of reverting automatically, so the flag must be checked.
        (bool success, bytes memory returnData) = logic.delegatecall(payload);
        if (!success) {
            // Bubble up B's revert data unchanged when there is any, so the
            // original reason reaches the user; otherwise use a clear error.
            if (returnData.length > 0) {
                assembly {
                    revert(add(returnData, 0x20), mload(returnData))
                }
            }
            revert DelegatecallFailed();
        }

        returnedValue = abi.decode(returnData, (uint256));
        emit DelegatecallExecuted(logic, newValue);
    }
}
