// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title CallTarget
/// @notice Contract "B" in this assignment: the contract that gets called.
/// @dev It deliberately exposes everything needed to observe a low-level
///      `call` from the outside: a stored value, the address the target
///      saw as `msg.sender`, a payable entry point, a plain ETH receiver,
///      and a function that always reverts. Watching which of these change
///      (and which do not) is how the tests prove what `call` really does.
contract CallTarget {
    /// @notice Thrown by {alwaysReverts} so callers can practise handling a
    ///         failed low-level call and reading its revert data.
    /// @param attemptedValue The value the caller tried to store.
    error CallTargetRejected(uint256 attemptedValue);

    /// @notice Emitted whenever the stored value changes.
    /// @param caller The `msg.sender` seen by this contract. When the call
    ///        arrives through {CallCaller}, this is the caller contract's
    ///        address, not the end user's address.
    /// @param newValue The value that was stored.
    event ValueSet(address indexed caller, uint256 newValue);

    /// @notice Emitted when plain ETH arrives through {receive}.
    /// @param sender The account that sent the ETH.
    /// @param amount The amount of ETH received, in wei.
    event EtherReceived(address indexed sender, uint256 amount);

    /// @notice The last value stored by {setValue} or {setValuePayable}.
    uint256 public value;

    /// @notice The `msg.sender` of the last successful `setValue` call.
    /// @dev With a low-level `call`, the target sees the calling *contract*
    ///      as `msg.sender`. This variable makes that visible in tests.
    address public lastCaller;

    /// @notice Stores `newValue`, remembers who called, and returns it.
    /// @dev The return value matters here: a low-level `call` hands the
    ///      caller raw return data, and the caller must decode it itself.
    ///      Returning the value gives the caller something real to decode.
    /// @param newValue The value to store.
    /// @return The value that was stored (the same as `newValue`).
    function setValue(uint256 newValue) external returns (uint256) {
        value = newValue;
        lastCaller = msg.sender;
        emit ValueSet(msg.sender, newValue);
        return newValue;
    }

    /// @notice Payable twin of {setValue}: stores the value and keeps any
    ///         ETH sent with the call.
    /// @dev A plain {setValue} is not payable, so a low-level call that
    ///      forwards ETH to it would fail. This function exists so the
    ///      caller can demonstrate `call{value: ...}` forwarding ETH and
    ///      data in a single call.
    /// @param newValue The value to store.
    /// @return The value that was stored (the same as `newValue`).
    function setValuePayable(uint256 newValue) external payable returns (uint256) {
        value = newValue;
        lastCaller = msg.sender;
        emit ValueSet(msg.sender, newValue);
        return newValue;
    }

    /// @notice Always reverts with {CallTargetRejected}.
    /// @dev A low-level `call` to this function does not revert the caller:
    ///      it returns `success == false` plus this error encoded as the
    ///      return data. The caller then chooses to ignore it, inspect it,
    ///      or re-throw ("bubble up") the exact same revert.
    /// @param attemptedValue Echoed back inside the custom error.
    function alwaysReverts(uint256 attemptedValue) external pure returns (uint256) {
        revert CallTargetRejected(attemptedValue);
    }

    /// @notice Accepts plain ETH transfers (empty call data).
    /// @dev Triggered by `target.call{value: amount}("")` as well as by an
    ///      ordinary transfer. The event makes the receipt observable.
    receive() external payable {
        emit EtherReceived(msg.sender, msg.value);
    }
}
