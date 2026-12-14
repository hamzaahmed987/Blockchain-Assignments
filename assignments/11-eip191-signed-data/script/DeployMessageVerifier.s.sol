// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {MessageVerifier} from "../src/MessageVerifier.sol";

/// @title DeployMessageVerifier
/// @notice Deploys the stateless EIP-191 message verifier. It needs no
///         configuration: verification is pure cryptography, so the same
///         contract works on every network unchanged.
contract DeployMessageVerifier is ScriptBase {
    /// @notice Runs the deployment inside a broadcast block.
    /// @return verifier The deployed message verifier.
    function run() external returns (MessageVerifier verifier) {
        vm.startBroadcast();
        verifier = new MessageVerifier();
        vm.stopBroadcast();
    }
}
