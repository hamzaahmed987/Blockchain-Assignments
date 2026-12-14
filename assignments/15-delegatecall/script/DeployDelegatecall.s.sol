// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {DelegateLogic} from "../src/DelegateLogic.sol";
import {DelegateCaller} from "../src/DelegateCaller.sol";

/// @title DeployDelegatecall
/// @notice Deploys the logic contract (B), then the caller (A) pointing at it.
/// @dev Order matters: A stores B's address in its constructor, so B must
///      exist first. Run with:
///      forge script assignments/15-delegatecall/script/DeployDelegatecall.s.sol \
///          --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
contract DeployDelegatecall is ScriptBase {
    /// @notice Deploys B, then A wired to B, and returns both addresses.
    /// @return logic The deployed {DelegateLogic} (contract B).
    /// @return caller The deployed {DelegateCaller} (contract A).
    function run() external returns (DelegateLogic logic, DelegateCaller caller) {
        vm.startBroadcast();
        logic = new DelegateLogic();
        caller = new DelegateCaller(address(logic));
        vm.stopBroadcast();
    }
}
