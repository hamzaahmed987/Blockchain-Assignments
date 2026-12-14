// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {CustomBridgeToken} from "../src/CustomBridgeToken.sol";
import {DestinationBridge} from "../src/DestinationBridge.sol";

/// @title DeployDestinationBridge
/// @notice Deploys the destination-chain half of the Assignment 21 custom
///         bridge: the token and the destination bridge, with the bridge
///         authorized to mint and the relayer account installed.
/// @dev Required environment variable:
///      - BRIDGE_RELAYER_ADDRESS: the relayer service's account, the only
///        address allowed to process transfers on this chain.
///      Optional: BRIDGE_DESTINATION_CHAIN_ID overrides the chain id
///      (default: the chain the script runs against). Example:
///      BRIDGE_RELAYER_ADDRESS=0x... \
///      forge script assignments/21-custom-cross-chain-bridge/script/DeployDestinationBridge.s.sol \
///          --rpc-url $DESTINATION_RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
contract DeployDestinationBridge is ScriptBase {
    /// @notice Runs the deployment.
    /// @return token The destination-chain bridge token.
    /// @return bridge The destination bridge the relayer calls.
    function run() external returns (CustomBridgeToken token, DestinationBridge bridge) {
        address relayer = vm.envAddress("BRIDGE_RELAYER_ADDRESS");
        uint256 destinationChainId = vm.envOr("BRIDGE_DESTINATION_CHAIN_ID", block.chainid);

        vm.startBroadcast();
        token = new CustomBridgeToken();
        bridge = new DestinationBridge(address(token), destinationChainId, relayer);
        token.setBridge(address(bridge));
        vm.stopBroadcast();
    }
}
