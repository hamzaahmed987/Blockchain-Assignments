// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {CallTarget} from "../src/CallTarget.sol";
import {CallCaller} from "../src/CallCaller.sol";

/// @title DeployLowLevelCall
/// @notice Deploys the target (B) and the caller (A) for Assignment 14.
/// @dev Run with:
///      forge script assignments/14-low-level-call/script/DeployLowLevelCall.s.sol \
///          --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
contract DeployLowLevelCall is ScriptBase {
    /// @notice Deploys both contracts and returns their addresses.
    /// @return target The deployed {CallTarget} (contract B).
    /// @return caller The deployed {CallCaller} (contract A).
    function run() external returns (CallTarget target, CallCaller caller) {
        vm.startBroadcast();
        target = new CallTarget();
        caller = new CallCaller();
        vm.stopBroadcast();
    }
}
