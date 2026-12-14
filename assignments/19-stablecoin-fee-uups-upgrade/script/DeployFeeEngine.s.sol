// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {FeeStablecoin} from "../src/FeeStablecoin.sol";
import {FeeCollateralToken} from "../src/FeeCollateralToken.sol";
import {FeeMockPriceFeed} from "../src/FeeMockPriceFeed.sol";
import {FeeEngineV1} from "../src/FeeEngineV1.sol";
import {FeeEngineV2} from "../src/FeeEngineV2.sol";
import {FeeEngineProxy} from "../src/FeeEngineProxy.sol";

/// @title DeployFeeEngine
/// @notice Deploys Assignment 19 in its V1 form: stablecoin, collateral,
///         price feed, FeeEngineV1 implementation and the ERC-1967 proxy
///         initialized with it. Stablecoin ownership goes to the proxy.
/// @dev Optional environment variables:
///      - FEE_INITIAL_PRICE_8_DECIMALS: starting collateral price with 8
///        decimals (default 200000000000 = $2,000).
///      - FEE_TREASURY_ADDRESS: when set, the script also performs the V2
///        upgrade in the same run, encoding `initializeV2(treasury)` as the
///        upgrade data so the $1 fee switches on atomically.
///      Example:
///      forge script assignments/19-stablecoin-fee-uups-upgrade/script/DeployFeeEngine.s.sol \
///          --rpc-url $RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
contract DeployFeeEngine is ScriptBase {
    /// @notice Runs the deployment.
    /// @return stablecoin The stablecoin token.
    /// @return collateral The collateral token.
    /// @return proxy The engine proxy users interact with.
    function run() external returns (FeeStablecoin stablecoin, FeeCollateralToken collateral, FeeEngineProxy proxy) {
        uint256 initialPrice = vm.envOr("FEE_INITIAL_PRICE_8_DECIMALS", uint256(2000e8));
        address treasury = vm.envOr("FEE_TREASURY_ADDRESS", address(0));

        vm.startBroadcast();
        stablecoin = new FeeStablecoin();
        collateral = new FeeCollateralToken();
        FeeMockPriceFeed feed = new FeeMockPriceFeed(int256(initialPrice));
        FeeEngineV1 implementationV1 = new FeeEngineV1();

        bytes memory initData =
            abi.encodeCall(FeeEngineV1.initialize, (address(stablecoin), address(collateral), address(feed)));
        proxy = new FeeEngineProxy(address(implementationV1), initData);

        // Mint/burn rights belong to the proxy, so the later V2 upgrade
        // needs no token-side change at all.
        stablecoin.transferOwnership(address(proxy));

        if (treasury != address(0)) {
            // Optional one-shot path: upgrade straight to V2 with the fee on.
            FeeEngineV2 implementationV2 = new FeeEngineV2();
            bytes memory initV2Data = abi.encodeCall(FeeEngineV2.initializeV2, (treasury));
            FeeEngineV1(address(proxy)).upgradeToAndCall(address(implementationV2), initV2Data);
        }
        vm.stopBroadcast();
    }
}
