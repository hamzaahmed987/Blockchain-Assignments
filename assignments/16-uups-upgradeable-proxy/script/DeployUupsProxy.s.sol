// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {UupsCounterV1} from "../src/CounterV1.sol";
import {UupsCounterProxy} from "../src/CounterProxy.sol";

/// @title DeployUupsProxy
/// @notice Deploys the V1 implementation and the proxy that fronts it.
/// @dev The deployer becomes the owner (the only address that may upgrade)
///      unless `COUNTER_OWNER` is set in the environment, and the counter
///      starts at `COUNTER_INITIAL_VALUE` (default 0). The initialize call
///      is encoded here and executed by the proxy constructor, so the proxy
///      is owned and initialised from the moment it exists.
///
///      Run with:
///      forge script assignments/16-uups-upgradeable-proxy/script/DeployUupsProxy.s.sol \
///          --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
contract DeployUupsProxy is ScriptBase {
    /// @notice Deploys V1, then the proxy initialised against it.
    /// @return implementation The deployed V1 implementation contract.
    /// @return proxy The deployed proxy — the address users interact with.
    function run() external returns (UupsCounterV1 implementation, UupsCounterProxy proxy) {
        address owner = vm.envOr("COUNTER_OWNER", msg.sender);
        uint256 initialValue = vm.envOr("COUNTER_INITIAL_VALUE", uint256(0));

        bytes memory initData = abi.encodeWithSignature("initialize(address,uint256)", owner, initialValue);

        vm.startBroadcast();
        implementation = new UupsCounterV1();
        proxy = new UupsCounterProxy(address(implementation), initData);
        vm.stopBroadcast();
    }
}
