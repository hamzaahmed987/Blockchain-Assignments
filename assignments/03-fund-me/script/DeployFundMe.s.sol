// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {FundMe} from "../src/FundMe.sol";

/// @title DeployFundMe
/// @notice Deploys {FundMe}; the broadcasting account becomes the owner.
/// @dev The owner is whoever signs the deployment transaction, so run this
///      script with the account that should be able to withdraw.
contract DeployFundMe is ScriptBase {
    /// @notice Runs the deployment.
    /// @dev Calls between `startBroadcast` and `stopBroadcast` become real
    ///      signed transactions when the script is run with `--broadcast`;
    ///      without that flag Foundry only simulates them.
    /// @return fundMe The deployed contract.
    function run() external returns (FundMe fundMe) {
        vm.startBroadcast();
        fundMe = new FundMe();
        vm.stopBroadcast();
    }
}
