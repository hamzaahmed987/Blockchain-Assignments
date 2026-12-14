// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {CreatorToken} from "../src/CreatorToken.sol";
import {CreatorNft} from "../src/CreatorNft.sol";
import {CreatorMarketplace} from "../src/CreatorMarketplace.sol";
import {ProjectFactory} from "../src/ProjectFactory.sol";

/// @title ProjectFactoryTest
/// @notice Tests for the project factory (Assignment 7).
/// @dev Covers the three promises of the factory: one call deploys and wires
///      all three contracts, the creator receives the initial token supply,
///      and the launched marketplace immediately works end to end. Registry
///      isolation between two creators is verified as well.
contract ProjectFactoryTest is TestBase {
    /// @dev Re-declared so the test can check the factory's event topics.
    ///      The deployed addresses are not known in advance, so only the
    ///      indexed creator topic is compared (see the expectEmit flags).
    event ProjectCreated(address indexed creator, address token, address nft, address marketplace, uint256 nftPrice);

    ProjectFactory internal factory;

    address internal hamza = address(0xAA42A);
    address internal sara = address(0x5A4A);
    address internal buyer = address(0xB04E4);

    uint256 internal constant INITIAL_SUPPLY = 1_000_000e18;
    uint256 internal constant NFT_PRICE = 10e18;

    /// @notice Deploys a fresh factory before every test.
    function setUp() public {
        factory = new ProjectFactory();
        vm.label(hamza, "Hamza (creator)");
        vm.label(sara, "Sara (creator)");
        vm.label(buyer, "Buyer");
    }

    /// @dev Helper: Hamza launches his project with the standard parameters.
    function _createHamzaProject() internal returns (address token, address nft, address marketplace) {
        vm.prank(hamza);
        return factory.createProject("Hamza Coin", "HMZ", INITIAL_SUPPLY, "Hamza Art", "HART", NFT_PRICE);
    }

    /// @notice One createProject call deploys token, NFT and marketplace,
    ///         records them against the creator, and emits ProjectCreated.
    function test_CreateProjectDeploysAllThree() public {
        // Only the creator topic can be predicted; the three deployed
        // addresses are fresh, so data/topic checks beyond topic1 are off.
        vm.expectEmit(true, false, false, false, address(factory));
        emit ProjectCreated(hamza, address(0), address(0), address(0), NFT_PRICE);

        (address token, address nft, address marketplace) = _createHamzaProject();

        // All three contracts exist at distinct, non-zero addresses.
        assertTrue(token != address(0));
        assertTrue(nft != address(0));
        assertTrue(marketplace != address(0));
        assertTrue(token != nft && nft != marketplace && token != marketplace);

        // The registry recorded exactly this project for the creator.
        assertEq(factory.getProjectCount(), 1);
        assertEq(factory.getCreatorProjectCount(hamza), 1);
        ProjectFactory.Project[] memory projects = factory.getProjectsByCreator(hamza);
        assertEq(projects.length, 1);
        assertEq(projects[0].creator, hamza);
        assertEq(projects[0].token, token);
        assertEq(projects[0].nft, nft);
        assertEq(projects[0].marketplace, marketplace);
        assertEq(projects[0].createdAt, block.timestamp);

        // The deployed contracts carry the creator's chosen identity, and
        // the marketplace is wired as the NFT's only minter.
        assertEq(CreatorToken(token).name(), "Hamza Coin");
        assertEq(CreatorToken(token).symbol(), "HMZ");
        assertEq(CreatorNft(nft).name(), "Hamza Art");
        assertEq(CreatorNft(nft).symbol(), "HART");
        assertEq(CreatorNft(nft).minter(), marketplace);
        assertEq(CreatorNft(nft).owner(), hamza); // Ownership handed to creator.
        assertEq(CreatorMarketplace(marketplace).nftPrice(), NFT_PRICE);
    }

    /// @notice The creator — not the factory — receives the initial supply.
    function test_CreatorReceivesInitialSupply() public {
        (address token,,) = _createHamzaProject();

        assertEq(CreatorToken(token).balanceOf(hamza), INITIAL_SUPPLY);
        assertEq(CreatorToken(token).totalSupply(), INITIAL_SUPPLY);
        assertEq(CreatorToken(token).balanceOf(address(factory)), 0);
        assertEq(CreatorToken(token).owner(), hamza);
    }

    /// @notice End to end: a buyer who received project tokens approves the
    ///         price, buys through the created marketplace, and owns the NFT.
    function test_BuyThroughCreatedMarketplace() public {
        (address token, address nft, address marketplace) = _createHamzaProject();

        // The creator distributes 100 HMZ to a community member.
        vm.prank(hamza);
        CreatorToken(token).transfer(buyer, 100e18);

        // The buyer approves exactly the price and buys.
        vm.startPrank(buyer);
        CreatorToken(token).approve(marketplace, NFT_PRICE);
        uint256 tokenId = CreatorMarketplace(marketplace).buyNft();
        vm.stopPrank();

        // Payment landed in the marketplace; the NFT belongs to the buyer.
        assertEq(tokenId, 1);
        assertEq(CreatorNft(nft).ownerOf(tokenId), buyer);
        assertEq(CreatorToken(token).balanceOf(buyer), 100e18 - NFT_PRICE);
        assertEq(CreatorToken(token).balanceOf(marketplace), NFT_PRICE);
        assertEq(CreatorToken(token).allowance(buyer, marketplace), 0);
    }

    /// @notice Buying without approval through a factory-made marketplace
    ///         reverts, exactly like the hand-deployed class marketplace.
    function test_BuyWithoutApprovalReverts() public {
        (address token,, address marketplace) = _createHamzaProject();

        vm.prank(hamza);
        CreatorToken(token).transfer(buyer, 100e18);

        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(CreatorToken.InsufficientAllowance.selector, marketplace, 0, NFT_PRICE));
        CreatorMarketplace(marketplace).buyNft();
    }

    /// @notice Two creators each see only their own projects, while the
    ///         global registry counts both.
    function test_TwoCreatorsSeeOnlyTheirOwnProjects() public {
        (address hamzaToken,,) = _createHamzaProject();

        vm.prank(sara);
        (address saraToken, address saraNft, address saraMarketplace) =
            factory.createProject("Sara Token", "SARA", 500_000e18, "Sara Cats", "SCAT", 3e18);

        // Global registry holds both projects.
        assertEq(factory.getProjectCount(), 2);
        assertEq(factory.getAllProjects().length, 2);

        // Each creator's list contains only their own project.
        assertEq(factory.getCreatorProjectCount(hamza), 1);
        assertEq(factory.getCreatorProjectCount(sara), 1);

        ProjectFactory.Project[] memory hamzaProjects = factory.getProjectsByCreator(hamza);
        assertEq(hamzaProjects[0].creator, hamza);
        assertEq(hamzaProjects[0].token, hamzaToken);

        ProjectFactory.Project[] memory saraProjects = factory.getProjectsByCreator(sara);
        assertEq(saraProjects[0].creator, sara);
        assertEq(saraProjects[0].token, saraToken);
        assertEq(saraProjects[0].nft, saraNft);
        assertEq(saraProjects[0].marketplace, saraMarketplace);

        // A wallet that created nothing has an empty list.
        assertEq(factory.getCreatorProjectCount(buyer), 0);
        assertEq(factory.getProjectsByCreator(buyer).length, 0);

        // Supplies went to the right creators, at the right sizes.
        assertEq(CreatorToken(hamzaToken).balanceOf(hamza), INITIAL_SUPPLY);
        assertEq(CreatorToken(saraToken).balanceOf(sara), 500_000e18);
        assertEq(CreatorToken(saraToken).balanceOf(hamza), 0);
    }

    /// @notice The same creator can launch a second, independent project;
    ///         both are recorded under that creator.
    function test_CreatorCanLaunchMultipleProjects() public {
        _createHamzaProject();

        vm.prank(hamza);
        factory.createProject("Hamza Game", "HGAME", 10_000e18, "Hamza Items", "HITEM", 1e18);

        assertEq(factory.getCreatorProjectCount(hamza), 2);
        assertEq(factory.getProjectCount(), 2);

        ProjectFactory.Project[] memory projects = factory.getProjectsByCreator(hamza);
        // The two projects are separate deployments with separate contracts.
        assertTrue(projects[0].token != projects[1].token);
        assertTrue(projects[0].marketplace != projects[1].marketplace);
    }
}
