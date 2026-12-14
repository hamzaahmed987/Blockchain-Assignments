// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {CreatorToken} from "./CreatorToken.sol";
import {CreatorNft} from "./CreatorNft.sol";
import {CreatorMarketplace} from "./CreatorMarketplace.sol";

/// @title ProjectFactory
/// @notice A factory that launches a complete creator project — token, NFT
///         collection and marketplace — in a single transaction
///         (Assignment 7).
/// @dev The factory pattern: instead of every creator deploying and wiring
///      three contracts by hand (and possibly wiring them wrong), anyone
///      calls `createProject` once and receives a fully working project:
///
///        1. A CreatorToken with the creator's name/symbol, initial supply
///           minted straight to the creator.
///        2. A CreatorNft collection with the creator's name/symbol.
///        3. A CreatorMarketplace selling those NFTs at the chosen price in
///           the creator's token.
///        4. The marketplace is registered as the NFT's only minter, and
///           collection ownership is handed to the creator.
///        5. The project is recorded against the creator and in the global
///           registry, so anyone can discover every launched project.
contract ProjectFactory {
    /// @notice One launched project: who created it, its three contracts,
    ///         and when it was created.
    struct Project {
        /// @notice The wallet that called `createProject`.
        address creator;
        /// @notice The project's CreatorToken contract.
        address token;
        /// @notice The project's CreatorNft contract.
        address nft;
        /// @notice The project's CreatorMarketplace contract.
        address marketplace;
        /// @notice Block timestamp at creation.
        uint256 createdAt;
    }

    /// @notice Emitted when a new project is launched through the factory.
    /// @param creator The wallet that created the project.
    /// @param token Address of the deployed CreatorToken.
    /// @param nft Address of the deployed CreatorNft.
    /// @param marketplace Address of the deployed CreatorMarketplace.
    /// @param nftPrice Price of one NFT in the project's token.
    event ProjectCreated(address indexed creator, address token, address nft, address marketplace, uint256 nftPrice);

    /// @dev Every project ever created, in creation order. This is the global
    ///      registry a frontend would list as "all projects".
    Project[] private _allProjects;

    /// @dev creator => that creator's projects, in creation order. Keeping a
    ///      per-creator list makes "show my projects" a single cheap read
    ///      instead of scanning the global registry.
    mapping(address creator => Project[] projects) private _projectsByCreator;

    /// @notice Launches a complete project in one transaction.
    /// @dev Deployment order resolves the circular dependency between the NFT
    ///      and the marketplace: token first, NFT second, marketplace third
    ///      (it needs both addresses), then the NFT is told that the
    ///      marketplace is its minter, and finally collection ownership moves
    ///      from the factory to the creator.
    /// @param tokenName Name of the creator's ERC-20 token.
    /// @param tokenSymbol Symbol of the creator's ERC-20 token.
    /// @param initialSupply Token supply minted to the creator, in smallest
    ///        units (1,000,000 tokens is `1_000_000e18`).
    /// @param nftName Name of the creator's ERC-721 collection.
    /// @param nftSymbol Symbol of the creator's ERC-721 collection.
    /// @param nftPrice Price of one NFT in the creator's token, in smallest
    ///        units (10 tokens is `10e18`).
    /// @return token Address of the deployed CreatorToken.
    /// @return nft Address of the deployed CreatorNft.
    /// @return marketplace Address of the deployed CreatorMarketplace.
    function createProject(
        string calldata tokenName,
        string calldata tokenSymbol,
        uint256 initialSupply,
        string calldata nftName,
        string calldata nftSymbol,
        uint256 nftPrice
    ) external returns (address token, address nft, address marketplace) {
        // 1. The creator's currency. The supply goes to msg.sender (the
        //    creator), not to this factory — see CreatorToken's constructor.
        CreatorToken creatorToken = new CreatorToken(tokenName, tokenSymbol, initialSupply, msg.sender);

        // 2. The creator's NFT collection. The factory is its first owner so
        //    it can wire the minter in step 4.
        CreatorNft creatorNft = new CreatorNft(nftName, nftSymbol);

        // 3. The project's shop, priced in the creator's own token.
        CreatorMarketplace creatorMarketplace =
            new CreatorMarketplace(address(creatorToken), address(creatorNft), nftPrice);

        // 4. Wire minting rights: only this project's marketplace may mint
        //    this project's NFTs, and only after a buyer pays.
        creatorNft.setMarketplace(address(creatorMarketplace));

        // 5. Hand the collection to the creator; the factory keeps no control
        //    over the project it launched.
        creatorNft.transferOwnership(msg.sender);

        // 6. Record the project in both registries before announcing it.
        Project memory project = Project({
            creator: msg.sender,
            token: address(creatorToken),
            nft: address(creatorNft),
            marketplace: address(creatorMarketplace),
            createdAt: block.timestamp
        });
        _allProjects.push(project);
        _projectsByCreator[msg.sender].push(project);

        emit ProjectCreated(msg.sender, project.token, project.nft, project.marketplace, nftPrice);

        return (project.token, project.nft, project.marketplace);
    }

    /// @notice Returns every project created by `creator`, oldest first.
    /// @param creator The wallet whose projects are requested.
    /// @return projects The creator's projects (empty if they created none).
    function getProjectsByCreator(address creator) external view returns (Project[] memory projects) {
        return _projectsByCreator[creator];
    }

    /// @notice Returns how many projects `creator` has launched.
    /// @param creator The wallet to count projects for.
    /// @return count Number of projects created by `creator`.
    function getCreatorProjectCount(address creator) external view returns (uint256 count) {
        return _projectsByCreator[creator].length;
    }

    /// @notice Returns the total number of projects ever launched.
    /// @return count Length of the global project registry.
    function getProjectCount() external view returns (uint256 count) {
        return _allProjects.length;
    }

    /// @notice Returns one project from the global registry by its index.
    /// @dev Together with `getProjectCount`, this lets a frontend page
    ///      through every project without one huge return value.
    /// @param index Position in the registry, starting at 0.
    /// @return project The project stored at `index`.
    function getProject(uint256 index) external view returns (Project memory project) {
        return _allProjects[index];
    }

    /// @notice Returns the full global registry of projects, oldest first.
    /// @return projects Every project ever created through this factory.
    function getAllProjects() external view returns (Project[] memory projects) {
        return _allProjects;
    }
}
