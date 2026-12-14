// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {ProjectFactory} from "../src/ProjectFactory.sol";

/// @title DeployProjectFactory
/// @notice Deploys the ProjectFactory (Assignment 7).
/// @dev The factory itself is the only contract deployed here. Projects are
///      launched afterwards by anyone calling `createProject(...)` on it —
///      each call deploys that creator's token, NFT and marketplace in one
///      transaction. Example after deployment (see README for full commands):
///        cast send <FACTORY> \
///          "createProject(string,string,uint256,string,string,uint256)" \
///          "Hamza Coin" "HMZ" 1000000000000000000000000 \
///          "Hamza Art" "HART" 10000000000000000000 \
///          --rpc-url <RPC_URL> --private-key <YOUR_KEY>
contract DeployProjectFactory is ScriptBase {
    /// @notice Deploys the factory, ready for creators to launch projects.
    /// @return factory The deployed ProjectFactory.
    function run() external returns (ProjectFactory factory) {
        vm.startBroadcast();
        factory = new ProjectFactory();
        vm.stopBroadcast();
    }
}
