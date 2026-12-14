// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title ClassNFT
/// @notice The ERC-721 collection sold by the class marketplace (Assignment 6).
/// @dev The key rule of this collection: only the marketplace contract may
///      mint. Students cannot mint for free by calling this contract directly;
///      the only path to a token is paying 5 ClassTokens through
///      `NftMarketplace.buyNft()`, which then calls `mint` here. The owner
///      wires the marketplace address once after deployment with
///      `setMarketplace`.
///
///      Token IDs are sequential starting at 1, and each token's URI is built
///      from a shared base URI plus its ID (for example
///      "ipfs://class-nft/1.json"), the standard collection pattern.
contract ClassNFT {
    // ---------------------------------------------------------------------
    // Errors
    // ---------------------------------------------------------------------

    /// @notice Thrown when an address that must not be zero is zero.
    error ZeroAddress();

    /// @notice Thrown when querying or moving a token that was never minted.
    /// @param tokenId The non-existent token ID that was requested.
    error TokenDoesNotExist(uint256 tokenId);

    /// @notice Thrown when `from` is not the current owner of the token.
    /// @param tokenId The token that was attempted to be moved.
    /// @param from The address incorrectly claimed to be the owner.
    error NotTokenOwner(uint256 tokenId, address from);

    /// @notice Thrown when the caller may not move or approve the token.
    /// @param tokenId The token involved.
    /// @param caller The unauthorized caller.
    error NotAuthorized(uint256 tokenId, address caller);

    /// @notice Thrown when approving the current owner.
    error ApprovalToCurrentOwner();

    /// @notice Thrown when anyone other than the marketplace tries to mint.
    /// @param caller The unauthorized caller.
    error OnlyMarketplaceCanMint(address caller);

    /// @notice Thrown when a non-owner calls an owner-only function.
    /// @param caller The unauthorized caller.
    error NotOwner(address caller);

    // ---------------------------------------------------------------------
    // Events (exactly as defined by EIP-721, plus the wiring event)
    // ---------------------------------------------------------------------

    /// @notice Emitted when a token changes owner; `from` is zero on mint.
    /// @param from Previous owner, or the zero address on mint.
    /// @param to New owner.
    /// @param tokenId The token that moved.
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);

    /// @notice Emitted when the approved address for a token changes.
    /// @param owner Current owner of the token.
    /// @param approved Newly approved address (zero clears approval).
    /// @param tokenId The token whose approval changed.
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);

    /// @notice Emitted when an operator is approved or un-approved for all
    ///         of an owner's tokens.
    /// @param owner The token owner granting or revoking operator rights.
    /// @param operator The address receiving or losing operator rights.
    /// @param approved True to grant, false to revoke.
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);

    /// @notice Emitted when the owner points this collection at its marketplace.
    /// @param marketplace The marketplace contract allowed to mint.
    event MarketplaceSet(address indexed marketplace);

    // ---------------------------------------------------------------------
    // State
    // ---------------------------------------------------------------------

    /// @notice Human-readable collection name.
    string public name;

    /// @notice Short collection ticker.
    string public symbol;

    /// @notice The deployer, who wires the marketplace address after deployment.
    address public owner;

    /// @notice The only address allowed to mint: the marketplace contract.
    /// @dev Zero until `setMarketplace` is called, which also means minting
    ///      is impossible before the system is fully wired.
    address public marketplace;

    /// @dev Shared metadata prefix; tokenURI appends "<tokenId>.json".
    string private _baseURI;

    /// @dev Next token ID to hand out; starts at 1 (ID 0 never exists).
    uint256 private _nextTokenId = 1;

    /// @dev tokenId => current owner; zero means "not minted".
    mapping(uint256 tokenId => address owner) private _owners;

    /// @dev owner => number of tokens owned, kept in sync on mint/transfer.
    mapping(address owner => uint256 balance) private _balances;

    /// @dev tokenId => single approved address for that token.
    mapping(uint256 tokenId => address approved) private _tokenApprovals;

    /// @dev owner => operator => may move all of the owner's tokens.
    mapping(address owner => mapping(address operator => bool approved)) private _operatorApprovals;

    // ---------------------------------------------------------------------
    // Constructor
    // ---------------------------------------------------------------------

    /// @notice Creates the collection. The marketplace is wired afterwards,
    ///         because the marketplace needs this contract's address first:
    ///         deploy token, deploy NFT, deploy marketplace, then call
    ///         `setMarketplace` (the deploy script does exactly this).
    /// @param name_ Collection name, e.g. "Class NFT".
    /// @param symbol_ Collection symbol, e.g. "CNFT".
    /// @param baseURI_ Metadata prefix, e.g. "ipfs://class-nft/".
    constructor(string memory name_, string memory symbol_, string memory baseURI_) {
        name = name_;
        symbol = symbol_;
        _baseURI = baseURI_;
        owner = msg.sender;
    }

    // ---------------------------------------------------------------------
    // Wiring
    // ---------------------------------------------------------------------

    /// @notice Sets the marketplace contract that is allowed to mint.
    /// @dev Owner-only, called once right after the marketplace is deployed.
    ///      Keeping this a separate step breaks the circular dependency:
    ///      the marketplace needs the NFT address in its constructor, and the
    ///      NFT needs the marketplace address to authorize minting.
    /// @param marketplace_ Address of the deployed NftMarketplace contract.
    function setMarketplace(address marketplace_) external {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        if (marketplace_ == address(0)) revert ZeroAddress();
        marketplace = marketplace_;
        emit MarketplaceSet(marketplace_);
    }

    // ---------------------------------------------------------------------
    // Minting (marketplace only)
    // ---------------------------------------------------------------------

    /// @notice Mints the next NFT in sequence to `to`.
    /// @dev Only the marketplace may call this, and it does so only after it
    ///      has successfully pulled the 5-token payment from the buyer. This
    ///      ordering guarantees nobody receives an NFT without paying.
    /// @param to The buyer receiving the new token.
    /// @return tokenId The ID assigned to the newly minted token.
    function mint(address to) external returns (uint256 tokenId) {
        if (msg.sender != marketplace) revert OnlyMarketplaceCanMint(msg.sender);
        if (to == address(0)) revert ZeroAddress();

        tokenId = _nextTokenId;
        _nextTokenId = tokenId + 1;

        _owners[tokenId] = to;
        _balances[to] += 1;

        emit Transfer(address(0), to, tokenId);
    }

    /// @notice Returns the total number of tokens minted so far.
    /// @return count How many tokens exist (IDs run 1..count).
    function totalSupply() external view returns (uint256 count) {
        return _nextTokenId - 1;
    }

    /// @notice Returns the ID the next mint will receive.
    /// @dev The marketplace reads this to know which token a purchase created.
    /// @return tokenId The upcoming token ID.
    function nextTokenId() external view returns (uint256 tokenId) {
        return _nextTokenId;
    }

    // ---------------------------------------------------------------------
    // Ownership reads
    // ---------------------------------------------------------------------

    /// @notice Returns how many tokens `owner_` currently holds.
    /// @param owner_ The wallet to count tokens for.
    /// @return balance Number of tokens owned.
    function balanceOf(address owner_) external view returns (uint256 balance) {
        if (owner_ == address(0)) revert ZeroAddress();
        return _balances[owner_];
    }

    /// @notice Returns the current owner of `tokenId`.
    /// @param tokenId The token to look up.
    /// @return owner_ The wallet that owns the token.
    function ownerOf(uint256 tokenId) public view returns (address owner_) {
        owner_ = _owners[tokenId];
        if (owner_ == address(0)) revert TokenDoesNotExist(tokenId);
    }

    /// @notice Returns the metadata URI for `tokenId`: base URI + ID + ".json".
    /// @param tokenId The token whose metadata is requested.
    /// @return uri The token's metadata URI.
    function tokenURI(uint256 tokenId) external view returns (string memory uri) {
        ownerOf(tokenId); // Existence check; reverts for unminted IDs.
        return string.concat(_baseURI, _toString(tokenId), ".json");
    }

    // ---------------------------------------------------------------------
    // Approvals
    // ---------------------------------------------------------------------

    /// @notice Approves `approved` to transfer `tokenId` for the owner.
    /// @param approved Address allowed to move this one token (zero clears).
    /// @param tokenId The token the approval applies to.
    function approve(address approved, uint256 tokenId) external {
        address tokenOwner = ownerOf(tokenId);
        if (approved == tokenOwner) revert ApprovalToCurrentOwner();
        if (msg.sender != tokenOwner && !_operatorApprovals[tokenOwner][msg.sender]) {
            revert NotAuthorized(tokenId, msg.sender);
        }
        _tokenApprovals[tokenId] = approved;
        emit Approval(tokenOwner, approved, tokenId);
    }

    /// @notice Returns the address approved to move `tokenId`, if any.
    /// @param tokenId The token to check.
    /// @return approved The approved address, or zero if none.
    function getApproved(uint256 tokenId) external view returns (address approved) {
        ownerOf(tokenId);
        return _tokenApprovals[tokenId];
    }

    /// @notice Grants or revokes `operator`'s right to move all caller tokens.
    /// @param operator Address receiving or losing operator rights.
    /// @param approved True to grant, false to revoke.
    function setApprovalForAll(address operator, bool approved) external {
        if (operator == address(0)) revert ZeroAddress();
        _operatorApprovals[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    /// @notice Checks whether `operator` may move all of `owner_`'s tokens.
    /// @param owner_ The token owner.
    /// @param operator The address whose operator rights are checked.
    /// @return approved True if the operator approval is active.
    function isApprovedForAll(address owner_, address operator) external view returns (bool approved) {
        return _operatorApprovals[owner_][operator];
    }

    // ---------------------------------------------------------------------
    // Transfers
    // ---------------------------------------------------------------------

    /// @notice Transfers `tokenId` from `from` to `to`.
    /// @dev Caller must be the owner, the per-token approved address, or an
    ///      operator approved for all. The per-token approval is cleared so
    ///      it cannot be reused against the new owner.
    /// @param from Current owner of the token.
    /// @param to New owner; must not be the zero address.
    /// @param tokenId The token being transferred.
    function transferFrom(address from, address to, uint256 tokenId) external {
        if (to == address(0)) revert ZeroAddress();

        address tokenOwner = ownerOf(tokenId);
        if (tokenOwner != from) revert NotTokenOwner(tokenId, from);

        bool authorized = msg.sender == tokenOwner || msg.sender == _tokenApprovals[tokenId]
            || _operatorApprovals[tokenOwner][msg.sender];
        if (!authorized) revert NotAuthorized(tokenId, msg.sender);

        if (_tokenApprovals[tokenId] != address(0)) {
            _tokenApprovals[tokenId] = address(0);
            emit Approval(tokenOwner, address(0), tokenId);
        }

        _balances[from] -= 1;
        _balances[to] += 1;
        _owners[tokenId] = to;

        emit Transfer(from, to, tokenId);
    }

    // ---------------------------------------------------------------------
    // ERC-165 interface detection
    // ---------------------------------------------------------------------

    /// @notice Reports whether this contract implements a given interface.
    /// @param interfaceId The 4-byte interface identifier being queried.
    /// @return supported True for ERC-165, ERC-721, and ERC-721 Metadata.
    function supportsInterface(bytes4 interfaceId) external pure returns (bool supported) {
        return
            interfaceId == 0x01ffc9a7 // ERC-165
                || interfaceId == 0x80ac58cd // ERC-721
                || interfaceId == 0x5b5e139f; // ERC-721 Metadata
    }

    // ---------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------

    /// @dev Converts a token ID to its decimal string for `tokenURI`.
    /// @param value The number to convert (always >= 1 for real tokens).
    /// @return text The decimal representation, e.g. "12".
    function _toString(uint256 value) private pure returns (string memory text) {
        if (value == 0) return "0";
        uint256 digits;
        uint256 temp = value;
        while (temp != 0) {
            digits++;
            temp /= 10;
        }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits--;
            buffer[digits] = bytes1(uint8(48 + (value % 10))); // 48 is ASCII '0'.
            value /= 10;
        }
        return string(buffer);
    }
}
