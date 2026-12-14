// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {MultiSigWallet} from "../src/MultiSigWallet.sol";

/// @title DeployMultiSigWallet
/// @notice Deploys the 2-of-3 multisignature wallet with owners read from
///         environment variables, so no address is hard-coded in the repo.
/// @dev Set OWNER_1, OWNER_2 and OWNER_3 to the three owner addresses before
///      running. They must be three distinct, non-zero addresses — the
///      wallet constructor enforces this and the deployment reverts
///      otherwise, which is the correct failure mode for a typo.
contract DeployMultiSigWallet is ScriptBase {
    /// @notice Runs the deployment inside a broadcast block.
    /// @return wallet The deployed multisignature wallet.
    function run() external returns (MultiSigWallet wallet) {
        address owner1 = vm.envAddress("OWNER_1");
        address owner2 = vm.envAddress("OWNER_2");
        address owner3 = vm.envAddress("OWNER_3");

        vm.startBroadcast();
        wallet = new MultiSigWallet(owner1, owner2, owner3);
        vm.stopBroadcast();
    }
}
