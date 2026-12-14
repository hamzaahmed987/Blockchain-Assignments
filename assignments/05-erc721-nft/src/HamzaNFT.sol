// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title HamzaNFT
/// @notice An ERC-721 non-fungible token (NFT) collection written from scratch.
/// @dev Unlike ERC-20, where every unit is interchangeable, each ERC-721 token
///      is unique: it has its own `tokenId`, exactly one owner at a time, and
///      its own metadata URI. This contract implements the core ERC-721 surface
///      (ownership, balances, approvals, transfers) plus the metadata extension
///      (`name`, `symbol`, `tokenURI`) and ERC-165 interface detection, with no
///      external libraries, so every rule can be read in one file.
///
///      Token IDs are assigned sequentially starting at 1. ID 0 is never used,
///      which makes "token does not exist" checks simple and unambiguous.
contract HamzaNFT {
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

    /// @notice Thrown when the caller is neither the owner, the approved
    ///         address for this token, nor an operator approved for all.
    /// @param tokenId The token the caller tried to move or approve.
    /// @param caller The unauthorized caller.
    error NotAuthorized(uint256 tokenId, address caller);

    /// @notice Thrown when approving the current owner (a meaningless approval).
    error ApprovalToCurrentOwner();

    // ---------------------------------------------------------------------
    // Events (exactly as defined by EIP-721)
    // ---------------------------------------------------------------------

    /// @notice Emitted when a token changes owner, including minting
    ///         (`from` is the zero address when a token is created).
    /// @param from Previous owner, or the zero address on mint.
    /// @param to New owner.
    /// @param tokenId The token that moved.
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);

    /// @notice Emitted when the approved address for a token changes.
    /// @param owner Current owner of the token.
    /// @param approved Newly approved address (zero address clears approval).
    /// @param tokenId The token whose approval changed.
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);

    /// @notice Emitted when an operator is approved or un-approved for all
    ///         of an owner's tokens.
    /// @param owner The token owner granting or revoking operator rights.
    /// @param operator The address receiving or losing operator rights.
    /// @param approved True to grant, false to revoke.
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);

    // ---------------------------------------------------------------------
    // State
    // ---------------------------------------------------------------------

    /// @notice Human-readable collection name, e.g. "Hamza NFT".
    string public name;

    /// @notice Short collection ticker, e.g. "HNFT".
    string public symbol;

    /// @dev The next token ID to hand out. Starts at 1 so that token ID 0 can
    ///      never exist and a zero value always means "no token".
    uint256 private _nextTokenId = 1;

    /// @dev tokenId => current owner. A zero address means "not minted".
    mapping(uint256 tokenId => address owner) private _owners;

    /// @dev owner => number of tokens owned. Kept in sync on every mint and
    ///      transfer so `balanceOf` is a cheap, constant-time read.
    mapping(address owner => uint256 balance) private _balances;

    /// @dev tokenId => metadata URI (usually an IPFS or HTTPS link to a JSON
    ///      file describing the artwork: name, description, image, traits).
    mapping(uint256 tokenId => string uri) private _tokenURIs;

    /// @dev tokenId => the single address approved to move that token.
    mapping(uint256 tokenId => address approved) private _tokenApprovals;

    /// @dev owner => operator => allowed to move ALL of the owner's tokens.
    ///      This is what marketplaces use after a user clicks "approve all".
    mapping(address owner => mapping(address operator => bool approved)) private _operatorApprovals;

    // ---------------------------------------------------------------------
    // Constructor
    // ---------------------------------------------------------------------

    /// @notice Creates the collection with its display name and symbol.
    /// @param name_ Collection name shown by wallets and marketplaces.
    /// @param symbol_ Collection symbol shown next to token IDs.
    constructor(string memory name_, string memory symbol_) {
        name = name_;
        symbol = symbol_;
    }

    // ---------------------------------------------------------------------
    // Minting
    // ---------------------------------------------------------------------

    /// @notice Mints a brand-new NFT to `to` and stores its metadata URI.
    /// @dev The token ID is taken from the auto-incrementing counter, so IDs
    ///      are always unique and sequential: 1, 2, 3, ... The `Transfer`
    ///      event is emitted from the zero address, which is how indexers and
    ///      wallets recognise a mint.
    /// @param to The wallet that will own the new token. Must not be zero,
    ///        because tokens sent to the zero address could never move again.
    /// @param uri Metadata URI for this specific token.
    /// @return tokenId The ID assigned to the newly minted token.
    function mint(address to, string calldata uri) external returns (uint256 tokenId) {
        if (to == address(0)) revert ZeroAddress();

        // Claim the next ID first, then advance the counter so the following
        // mint can never reuse it.
        tokenId = _nextTokenId;
        _nextTokenId = tokenId + 1;

        _owners[tokenId] = to;
        _balances[to] += 1;
        _tokenURIs[tokenId] = uri;

        emit Transfer(address(0), to, tokenId);
    }

    /// @notice Returns the total number of tokens minted so far.
    /// @dev Because IDs start at 1 and never repeat, the count is simply the
    ///      next ID minus one.
    /// @return count How many tokens exist in this collection.
    function totalSupply() external view returns (uint256 count) {
        return _nextTokenId - 1;
    }

    // ---------------------------------------------------------------------
    // Ownership reads
    // ---------------------------------------------------------------------

    /// @notice Returns how many tokens `owner` currently holds.
    /// @param owner The wallet to count tokens for.
    /// @return balance Number of tokens owned by `owner`.
    function balanceOf(address owner) external view returns (uint256 balance) {
        // The zero address can never own anything; EIP-721 requires a revert
        // here instead of silently returning 0 for an invalid query.
        if (owner == address(0)) revert ZeroAddress();
        return _balances[owner];
    }

    /// @notice Returns the current owner of `tokenId`.
    /// @param tokenId The token to look up.
    /// @return owner The wallet that owns the token.
    function ownerOf(uint256 tokenId) public view returns (address owner) {
        owner = _owners[tokenId];
        if (owner == address(0)) revert TokenDoesNotExist(tokenId);
    }

    /// @notice Returns the metadata URI stored for `tokenId` at mint time.
    /// @param tokenId The token whose metadata is requested.
    /// @return uri The token's metadata URI.
    function tokenURI(uint256 tokenId) external view returns (string memory uri) {
        // Reuse ownerOf purely for its existence check: asking for metadata
        // of a token that does not exist must revert, per the metadata spec.
        ownerOf(tokenId);
        return _tokenURIs[tokenId];
    }

    // ---------------------------------------------------------------------
    // Approvals
    // ---------------------------------------------------------------------

    /// @notice Approves `approved` to transfer `tokenId` on the owner's behalf.
    /// @dev Only the token owner, or an operator the owner approved for all,
    ///      may set this. Approving the zero address clears any approval.
    /// @param approved The address allowed to move this one token.
    /// @param tokenId The token the approval applies to.
    function approve(address approved, uint256 tokenId) external {
        address owner = ownerOf(tokenId);
        if (approved == owner) revert ApprovalToCurrentOwner();
        if (msg.sender != owner && !_operatorApprovals[owner][msg.sender]) {
            revert NotAuthorized(tokenId, msg.sender);
        }

        _tokenApprovals[tokenId] = approved;
        emit Approval(owner, approved, tokenId);
    }

    /// @notice Returns the address approved to move `tokenId`, if any.
    /// @param tokenId The token to check.
    /// @return approved The approved address, or zero if none is set.
    function getApproved(uint256 tokenId) external view returns (address approved) {
        ownerOf(tokenId); // Reverts for non-existent tokens, as the spec requires.
        return _tokenApprovals[tokenId];
    }

    /// @notice Grants or revokes `operator`'s right to move ALL of the
    ///         caller's tokens in this collection.
    /// @dev This is the approval marketplaces ask for when listing: one
    ///      signature lets the marketplace transfer whichever token sells.
    /// @param operator The address receiving or losing operator rights.
    /// @param approved True to grant operator rights, false to revoke them.
    function setApprovalForAll(address operator, bool approved) external {
        if (operator == address(0)) revert ZeroAddress();
        _operatorApprovals[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    /// @notice Checks whether `operator` may move all of `owner`'s tokens.
    /// @param owner The token owner.
    /// @param operator The address whose operator rights are checked.
    /// @return approved True if the operator approval is active.
    function isApprovedForAll(address owner, address operator) external view returns (bool approved) {
        return _operatorApprovals[owner][operator];
    }

    // ---------------------------------------------------------------------
    // Transfers
    // ---------------------------------------------------------------------

    /// @notice Transfers `tokenId` from `from` to `to`.
    /// @dev The caller must be the owner, the address approved for this token,
    ///      or an operator approved for all of the owner's tokens. Any
    ///      per-token approval is cleared on transfer, so a previous approval
    ///      can never be reused against the new owner.
    /// @param from Current owner of the token.
    /// @param to New owner. Must not be the zero address.
    /// @param tokenId The token being transferred.
    function transferFrom(address from, address to, uint256 tokenId) external {
        if (to == address(0)) revert ZeroAddress();

        address owner = ownerOf(tokenId); // Also proves the token exists.
        if (owner != from) revert NotTokenOwner(tokenId, from);

        bool callerIsOwner = msg.sender == owner;
        bool callerIsApproved = msg.sender == _tokenApprovals[tokenId];
        bool callerIsOperator = _operatorApprovals[owner][msg.sender];
        if (!callerIsOwner && !callerIsApproved && !callerIsOperator) {
            revert NotAuthorized(tokenId, msg.sender);
        }

        // Clear the per-token approval before ownership changes hands.
        if (_tokenApprovals[tokenId] != address(0)) {
            _tokenApprovals[tokenId] = address(0);
            emit Approval(owner, address(0), tokenId);
        }

        // Move ownership and keep both balances in sync. When from == to the
        // decrement and increment cancel out, which is the correct result.
        _balances[from] -= 1;
        _balances[to] += 1;
        _owners[tokenId] = to;

        emit Transfer(from, to, tokenId);
    }

    // ---------------------------------------------------------------------
    // ERC-165 interface detection
    // ---------------------------------------------------------------------

    /// @notice Reports whether this contract implements a given interface.
    /// @dev Wallets and marketplaces call this to discover what a contract is
    ///      before interacting with it. The IDs are the standard ones from
    ///      EIP-165 (0x01ffc9a7), EIP-721 (0x80ac58cd) and the ERC-721
    ///      metadata extension (0x5b5e139f).
    /// @param interfaceId The 4-byte interface identifier being queried.
    /// @return supported True if the interface is implemented.
    function supportsInterface(bytes4 interfaceId) external pure returns (bool supported) {
        return
            interfaceId == 0x01ffc9a7 // ERC-165
                || interfaceId == 0x80ac58cd // ERC-721
                || interfaceId == 0x5b5e139f; // ERC-721 Metadata
    }
}
