// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {DscToken} from "../src/DscToken.sol";
import {CollateralToken} from "../src/CollateralToken.sol";
import {MockPriceFeed} from "../src/MockPriceFeed.sol";
import {StablecoinEngine} from "../src/StablecoinEngine.sol";

/// @title DeployDscStablecoin
/// @notice Deploys the Assignment 18 stablecoin system: DSC token, collateral
///         token, mock ETH/USD feed and engine, then hands DSC ownership to
///         the engine so only the engine can mint and burn.
/// @dev The starting collateral price can be set with the environment
///      variable DSC_INITIAL_PRICE_8_DECIMALS (default 200000000000, which
///      is $2,000 with the feed's 8 decimals). Example:
///      forge script assignments/18-collateral-backed-stablecoin/script/DeployDscStablecoin.s.sol \
///          --rpc-url $RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
contract DeployDscStablecoin is ScriptBase {
    /// @notice Runs the deployment and returns the deployed contracts.
    /// @return dsc The DSC token.
    /// @return collateral The collateral token.
    /// @return feed The mock price feed.
    /// @return engine The stablecoin engine.
    function run()
        external
        returns (DscToken dsc, CollateralToken collateral, MockPriceFeed feed, StablecoinEngine engine)
    {
        uint256 initialPrice = vm.envOr("DSC_INITIAL_PRICE_8_DECIMALS", uint256(2000e8));

        vm.startBroadcast();
        dsc = new DscToken();
        collateral = new CollateralToken();
        feed = new MockPriceFeed(int256(initialPrice));
        engine = new StablecoinEngine(address(dsc), address(collateral), address(feed));
        // The crucial step: from here on only the engine can create DSC,
        // and only against overcollateralized positions.
        dsc.transferOwnership(address(engine));
        vm.stopBroadcast();
    }
}
