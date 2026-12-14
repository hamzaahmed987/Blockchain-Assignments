// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {EscrowV1} from "../src/EscrowV1.sol";
import {EscrowV2} from "../src/EscrowV2.sol";

/// @title UpgradeEscrow — upgrades the live proxy from EscrowV1 to EscrowV2
/// @notice The proxy address, every escrow and every deposited wei stay
///         exactly where they are; only the logic changes.
///
///         Usage (PROXY_ADDRESS is printed by DeployEscrow):
///           PROXY_ADDRESS=0x... forge script script/UpgradeEscrow.s.sol \
///             --rpc-url http://127.0.0.1:8545 \
///             --private-key <owner-private-key> --broadcast
///         Must be run by the owner account, because EscrowV1's
///         `_authorizeUpgrade` is `onlyOwner`.
contract UpgradeEscrow is Script {
    function run() external returns (address newImplementation) {
        address proxy = vm.envAddress("PROXY_ADDRESS");

        console.log("Proxy:", proxy);
        console.log("Version before upgrade:", EscrowV1(proxy).version());
        console.log("Escrows before upgrade:", EscrowV1(proxy).escrowCount());

        vm.startBroadcast();

        // 1. Deploy the V2 implementation.
        EscrowV2 escrowV2 = new EscrowV2();
        newImplementation = address(escrowV2);

        // 2. Point the proxy at V2 and run initializeV2() atomically,
        //    so the upgrade and its setup happen in one transaction.
        EscrowV1(proxy).upgradeToAndCall(newImplementation, abi.encodeCall(EscrowV2.initializeV2, ()));

        vm.stopBroadcast();

        console.log("EscrowV2 implementation:", newImplementation);
        console.log("Version after upgrade:", EscrowV2(proxy).version());
        console.log("Escrows after upgrade:", EscrowV2(proxy).escrowCount());
    }
}
