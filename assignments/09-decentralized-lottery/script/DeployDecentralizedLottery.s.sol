// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {TestUsdc} from "../src/TestUsdc.sol";
import {DecentralizedLottery} from "../src/DecentralizedLottery.sol";

/// @title LotteryEnvVm
/// @notice The extra cheatcode this script needs: reading a bytes32 (the VRF
///         key hash) from an environment variable.
interface LotteryEnvVm {
    /// @notice Reads a bytes32 value (0x-prefixed hex) from the environment.
    function envBytes32(string calldata name) external view returns (bytes32);
}

/// @title DeployDecentralizedLottery
/// @notice Deploys the lottery, reading every network-specific value from
///         environment variables so the same script works on any testnet.
/// @dev Required environment variables:
///        VRF_COORDINATOR_ADDRESS - the network's VRF v2.5 coordinator,
///          copied from the Chainlink VRF supported-networks documentation.
///        VRF_SUBSCRIPTION_ID - id of your funded subscription, created in
///          the Chainlink VRF subscription UI.
///        VRF_KEY_HASH - the gas lane key hash for the network, from the
///          same Chainlink documentation page as the coordinator address.
///      Optional:
///        LOTTERY_USDC_ADDRESS - existing USDC token; when unset a fresh
///          {TestUsdc} faucet token is deployed alongside the lottery.
///        LOTTERY_ENTRY_FEE - entry fee in base units (default 10 USDC).
///        LOTTERY_INTERVAL_SECONDS - round length (default 3600).
///      After deployment, add the lottery address as a consumer of the VRF
///      subscription and register a time-based Automation upkeep pointing
///      at the lottery (see the assignment README for the exact steps).
contract DeployDecentralizedLottery is ScriptBase {
    /// @notice Cheatcode handle for bytes32 environment values.
    LotteryEnvVm internal constant envVm = LotteryEnvVm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    /// @notice Runs the deployment inside a broadcast block, so every
    ///         contract creation becomes a real transaction signed by the
    ///         account passed to `forge script`.
    /// @return lottery The deployed lottery contract.
    /// @return usdc The USDC token the lottery was configured with.
    function run() external returns (DecentralizedLottery lottery, TestUsdc usdc) {
        address coordinator = vm.envAddress("VRF_COORDINATOR_ADDRESS");
        uint256 subscriptionId = vm.envUint("VRF_SUBSCRIPTION_ID");
        bytes32 keyHash = envVm.envBytes32("VRF_KEY_HASH");
        uint256 entryFee = vm.envOr("LOTTERY_ENTRY_FEE", uint256(10_000_000));
        uint256 interval = vm.envOr("LOTTERY_INTERVAL_SECONDS", uint256(3600));
        address usdcAddress = vm.envOr("LOTTERY_USDC_ADDRESS", address(0));

        vm.startBroadcast();
        if (usdcAddress == address(0)) {
            // No token configured: deploy the faucet token so players can
            // mint themselves test USDC and enter straight away.
            usdc = new TestUsdc();
            usdcAddress = address(usdc);
        } else {
            usdc = TestUsdc(usdcAddress);
        }
        lottery = new DecentralizedLottery(usdcAddress, coordinator, subscriptionId, keyHash, entryFee, interval);
        vm.stopBroadcast();
    }
}
