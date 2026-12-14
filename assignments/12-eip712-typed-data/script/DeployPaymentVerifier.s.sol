// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {PaymentVerifier} from "../src/PaymentVerifier.sol";

/// @title DeployPaymentVerifier
/// @notice Deploys the EIP-712 payment verifier. No configuration is needed:
///         the domain separator is derived at deployment from the contract
///         name, version, chain id and the deployed address itself.
contract DeployPaymentVerifier is ScriptBase {
    /// @notice Runs the deployment inside a broadcast block.
    /// @return verifier The deployed payment verifier.
    function run() external returns (PaymentVerifier verifier) {
        vm.startBroadcast();
        verifier = new PaymentVerifier();
        vm.stopBroadcast();
    }
}
