// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {CustomBridgeToken} from "../src/CustomBridgeToken.sol";
import {SourceBridge} from "../src/SourceBridge.sol";

/// @title DeploySourceBridge
/// @notice Deploys the source-chain half of the Assignment 21 custom bridge:
///         the token and the source bridge, with the bridge authorized to
///         burn.
/// @dev The chain id defaults to the chain the script runs against and can
///      be overridden with BRIDGE_SOURCE_CHAIN_ID. Example:
///      forge script assignments/21-custom-cross-chain-bridge/script/DeploySourceBridge.s.sol \
///          --rpc-url $SOURCE_RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
contract DeploySourceBridge is ScriptBase {
    /// @notice Runs the deployment.
    /// @return token The source-chain bridge token.
    /// @return bridge The source bridge users call to start transfers.
    function run() external returns (CustomBridgeToken token, SourceBridge bridge) {
        uint256 sourceChainId = vm.envOr("BRIDGE_SOURCE_CHAIN_ID", block.chainid);

        vm.startBroadcast();
        token = new CustomBridgeToken();
        bridge = new SourceBridge(address(token), sourceChainId);
        token.setBridge(address(bridge));
        vm.stopBroadcast();
    }
}
