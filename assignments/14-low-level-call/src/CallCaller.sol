// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title CallCaller
/// @notice Contract "A" in this assignment: it talks to a target contract
///         using only the low-level `address.call` primitive.
/// @dev A normal interface call (`ITarget(target).setValue(x)`) lets the
///      compiler build the call data, check success, bubble up reverts and
///      decode the return value for you. A low-level `call` does none of
///      that automatically:
///
///      1. You encode the call data yourself with `abi.encodeWithSignature`.
///      2. It returns `(bool success, bytes memory returnData)` instead of
///         reverting when the target fails.
///      3. You must check `success` yourself — forgetting to is one of the
///         classic Solidity bugs, because a failed call then looks like a
///         successful one.
///      4. You decode `returnData` yourself with `abi.decode`.
///
///      This contract shows both styles of handling failure: recording the
///      `success` flag and carrying on, and bubbling the target's revert
///      data up so the whole transaction reverts with the original reason.
contract CallCaller {
    /// @notice Emitted after every low-level call this contract makes.
    /// @param target The contract that was called.
    /// @param success The success flag returned by `call`.
    /// @param returnData Raw bytes returned by the target: ABI-encoded
    ///        return values on success, ABI-encoded revert data on failure.
    event CallExecuted(address indexed target, bool success, bytes returnData);

    /// @notice The success flag of the most recent low-level call.
    bool public lastSuccess;

    /// @notice The decoded return value of the most recent successful call
    ///         that returned a `uint256`. Left unchanged by failed calls.
    uint256 public lastReturnedValue;

    /// @notice The target of the most recent low-level call.
    address public lastTarget;

    /// @notice Calls `setValue(uint256)` on `target` with a low-level call.
    /// @dev The target sees *this* contract as `msg.sender`, and its storage
    ///      is the storage that changes — the two facts that define `call`.
    /// @param target The contract to call (expected to expose `setValue`).
    /// @param newValue The value to ask the target to store.
    /// @return success Whether the call succeeded.
    /// @return returnedValue The value decoded from the target's return data
    ///         (zero when the call failed).
    function callSetValue(address target, uint256 newValue) external returns (bool success, uint256 returnedValue) {
        // Build the call data by hand: 4-byte function selector followed by
        // the ABI-encoded argument. This is exactly what the compiler would
        // generate for an interface call, written out explicitly.
        bytes memory payload = abi.encodeWithSignature("setValue(uint256)", newValue);

        // The low-level call itself. If the target reverts, execution does
        // NOT stop here; `success` is false and `returnData` holds the
        // encoded revert reason instead.
        bytes memory returnData;
        (success, returnData) = target.call(payload);

        // Only decode when the call succeeded and actually returned a word.
        // Decoding revert data as if it were a uint256 would silently
        // produce a meaningless number.
        if (success && returnData.length >= 32) {
            returnedValue = abi.decode(returnData, (uint256));
            lastReturnedValue = returnedValue;
        }

        lastSuccess = success;
        lastTarget = target;
        emit CallExecuted(target, success, returnData);
    }

    /// @notice Calls `setValue(uint256)` and reverts if the target reverts,
    ///         re-throwing the target's exact revert data.
    /// @dev This "bubbling" style is what interface calls do automatically.
    ///      Re-throwing the original bytes (rather than a generic error)
    ///      preserves custom errors and reasons for the end user.
    /// @param target The contract to call.
    /// @param newValue The value to ask the target to store.
    /// @return returnedValue The value decoded from the target's return data.
    function callSetValueOrRevert(address target, uint256 newValue) external returns (uint256 returnedValue) {
        bytes memory payload = abi.encodeWithSignature("setValue(uint256)", newValue);
        (bool success, bytes memory returnData) = target.call(payload);

        if (!success) {
            _bubbleRevert(returnData);
        }

        returnedValue = abi.decode(returnData, (uint256));
        lastSuccess = true;
        lastReturnedValue = returnedValue;
        lastTarget = target;
        emit CallExecuted(target, true, returnData);
    }

    /// @notice Calls the target's always-reverting function and simply
    ///         records the failure instead of reverting.
    /// @dev Demonstrates the defining behaviour of `call`: the target's
    ///      revert is contained. This function itself succeeds, with
    ///      `lastSuccess == false` as the evidence.
    /// @param target The contract to call.
    /// @param attemptedValue Passed through to the reverting function and
    ///        echoed inside its custom error.
    /// @return success Always false for a target that reverts as designed.
    /// @return returnData The raw revert data returned by the target.
    function callAlwaysReverts(address target, uint256 attemptedValue)
        external
        returns (bool success, bytes memory returnData)
    {
        bytes memory payload = abi.encodeWithSignature("alwaysReverts(uint256)", attemptedValue);
        (success, returnData) = target.call(payload);

        lastSuccess = success;
        lastTarget = target;
        emit CallExecuted(target, success, returnData);
    }

    /// @notice Calls the target's always-reverting function and bubbles its
    ///         revert up, so this whole call reverts with the target's error.
    /// @param target The contract to call.
    /// @param attemptedValue Passed through to the reverting function.
    function callAlwaysRevertsOrRevert(address target, uint256 attemptedValue) external {
        bytes memory payload = abi.encodeWithSignature("alwaysReverts(uint256)", attemptedValue);
        (bool success, bytes memory returnData) = target.call(payload);

        if (!success) {
            _bubbleRevert(returnData);
        }
    }

    /// @notice Forwards the ETH sent with this call to `target` while also
    ///         asking it to store `newValue`, in one low-level call.
    /// @dev `call{value: msg.value}` is how a contract sends ETH together
    ///      with call data. The target function must be `payable` (here
    ///      `setValuePayable`), otherwise the call fails and `success`
    ///      comes back false. The ETH leaves this contract's balance and
    ///      arrives in the target's balance as part of the same call.
    /// @param target The contract to call and pay.
    /// @param newValue The value to ask the target to store.
    /// @return success Whether the call (and ETH transfer) succeeded.
    /// @return returnedValue The value decoded from the target's return data.
    function callWithValue(address target, uint256 newValue)
        external
        payable
        returns (bool success, uint256 returnedValue)
    {
        bytes memory payload = abi.encodeWithSignature("setValuePayable(uint256)", newValue);
        bytes memory returnData;
        (success, returnData) = target.call{value: msg.value}(payload);

        if (success && returnData.length >= 32) {
            returnedValue = abi.decode(returnData, (uint256));
            lastReturnedValue = returnedValue;
        }

        lastSuccess = success;
        lastTarget = target;
        emit CallExecuted(target, success, returnData);
    }

    /// @notice Sends plain ETH to `target` with empty call data.
    /// @dev Empty data triggers the target's `receive()` function. This is
    ///      also the recommended way to send ETH from a contract: `call`
    ///      forwards all remaining gas, unlike `transfer`/`send` which cap
    ///      the recipient at 2,300 gas and break for many contract wallets.
    /// @param target The contract (or account) to pay.
    /// @return success Whether the ETH transfer succeeded.
    function sendEther(address target) external payable returns (bool success) {
        bytes memory returnData;
        (success, returnData) = target.call{value: msg.value}("");

        lastSuccess = success;
        lastTarget = target;
        emit CallExecuted(target, success, returnData);
    }

    /// @notice Accepts ETH so this contract can hold a balance to forward.
    receive() external payable {}

    /// @dev Re-throws `returnData` as this call's revert data, byte for byte.
    ///      Assembly is needed because Solidity has no "revert with these
    ///      exact bytes" statement: `revert` takes a string or a custom
    ///      error, both of which would wrap the original reason. The memory
    ///      layout of `bytes` is a length word followed by the data, so the
    ///      revert payload starts 32 bytes in.
    /// @param returnData The revert data captured from a failed `call`.
    function _bubbleRevert(bytes memory returnData) internal pure {
        assembly {
            revert(add(returnData, 0x20), mload(returnData))
        }
    }
}
