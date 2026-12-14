// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title ClassToken
/// @notice The ERC-20 currency of the class NFT marketplace (Assignment 6).
/// @dev Students receive ClassTokens from the teacher (the contract owner,
///      who is the only address allowed to mint) and spend exactly 5 tokens
///      in the marketplace to mint one class NFT. The token is a complete,
///      self-contained ERC-20: balances, allowances, `transfer`,
///      `transferFrom`, `approve`, and the standard `Transfer` / `Approval`
///      events. The allowance mechanism is what lets the marketplace pull the
///      payment from the buyer inside `buyNft()`.
contract ClassToken {
    // ---------------------------------------------------------------------
    // Errors
    // ---------------------------------------------------------------------

    /// @notice Thrown when an address that must not be zero is zero.
    error ZeroAddress();

    /// @notice Thrown when an account tries to spend more than it holds.
    /// @param account The account with insufficient balance.
    /// @param balance The account's current balance.
    /// @param needed The amount that was attempted to be spent.
    error InsufficientBalance(address account, uint256 balance, uint256 needed);

    /// @notice Thrown when a spender tries to move more than its allowance.
    /// @param spender The address attempting the transfer.
    /// @param allowance The spender's current allowance.
    /// @param needed The amount that was attempted to be spent.
    error InsufficientAllowance(address spender, uint256 allowance, uint256 needed);

    /// @notice Thrown when a non-owner calls an owner-only function.
    /// @param caller The unauthorized caller.
    error NotOwner(address caller);

    // ---------------------------------------------------------------------
    // Events (exactly as defined by EIP-20)
    // ---------------------------------------------------------------------

    /// @notice Emitted whenever tokens move, including minting (`from` is the
    ///         zero address when new tokens are created).
    /// @param from Sender, or the zero address on mint.
    /// @param to Recipient.
    /// @param value Amount of tokens moved, in the smallest unit (wei-style).
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when an owner sets how much a spender may move.
    /// @param owner The token holder granting the allowance.
    /// @param spender The address allowed to spend on the owner's behalf.
    /// @param value The new total allowance.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    // ---------------------------------------------------------------------
    // State
    // ---------------------------------------------------------------------

    /// @notice Human-readable token name shown by wallets.
    string public name;

    /// @notice Short token ticker shown by wallets.
    string public symbol;

    /// @notice Decimal places, matching the ETH convention: 1 token = 1e18
    ///         smallest units, so the 5-token NFT price is written `5e18`.
    uint8 public constant decimals = 18;

    /// @notice Total tokens ever minted. There is no burning, so this only grows.
    uint256 public totalSupply;

    /// @notice The teacher/deployer: the only address allowed to mint tokens
    ///         for distribution to the class.
    address public owner;

    /// @dev account => token balance in smallest units.
    mapping(address account => uint256 balance) private _balances;

    /// @dev owner => spender => amount the spender may still move. This is
    ///      the permission the marketplace spends when a student buys an NFT.
    mapping(address owner => mapping(address spender => uint256 amount)) private _allowances;

    // ---------------------------------------------------------------------
    // Constructor
    // ---------------------------------------------------------------------

    /// @notice Creates the class token and records the deployer as owner.
    /// @param name_ Token name, e.g. "Class Token".
    /// @param symbol_ Token symbol, e.g. "CLASS".
    constructor(string memory name_, string memory symbol_) {
        name = name_;
        symbol = symbol_;
        owner = msg.sender;
    }

    // ---------------------------------------------------------------------
    // Minting (owner only, for class distribution)
    // ---------------------------------------------------------------------

    /// @notice Mints new tokens to `to`. Only the owner (teacher) can mint.
    /// @dev This is how students receive their spending money for the
    ///      marketplace: the teacher mints, for example, 100 CLASS to each
    ///      student wallet before the buying exercise begins.
    /// @param to Recipient of the new tokens.
    /// @param amount Amount to mint, in smallest units (100 tokens = 100e18).
    function mint(address to, uint256 amount) external {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        if (to == address(0)) revert ZeroAddress();

        totalSupply += amount;
        _balances[to] += amount;

        emit Transfer(address(0), to, amount);
    }

    // ---------------------------------------------------------------------
    // ERC-20 reads
    // ---------------------------------------------------------------------

    /// @notice Returns the token balance of `account`.
    /// @param account The wallet to look up.
    /// @return balance Balance in smallest units.
    function balanceOf(address account) external view returns (uint256 balance) {
        return _balances[account];
    }

    /// @notice Returns how much `spender` may still move on behalf of `owner_`.
    /// @param owner_ The token holder who granted the allowance.
    /// @param spender The address allowed to spend.
    /// @return remaining The unused allowance in smallest units.
    function allowance(address owner_, address spender) external view returns (uint256 remaining) {
        return _allowances[owner_][spender];
    }

    // ---------------------------------------------------------------------
    // ERC-20 transfers and approvals
    // ---------------------------------------------------------------------

    /// @notice Moves `amount` of the caller's own tokens to `to`.
    /// @param to Recipient wallet.
    /// @param amount Amount to send, in smallest units.
    /// @return success Always true; failures revert instead of returning false.
    function transfer(address to, uint256 amount) external returns (bool success) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Approves `spender` to move up to `amount` of the caller's tokens.
    /// @dev A student calls this with the marketplace address and exactly
    ///      `5e18` before buying, so the marketplace can pull the price and
    ///      nothing more. The approval overwrites any previous allowance.
    /// @param spender The address allowed to spend (the marketplace).
    /// @param amount Maximum amount the spender may move, in smallest units.
    /// @return success Always true; failures revert instead of returning false.
    function approve(address spender, uint256 amount) external returns (bool success) {
        if (spender == address(0)) revert ZeroAddress();
        _allowances[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice Moves `amount` from `from` to `to`, spending the caller's allowance.
    /// @dev This is the function the marketplace calls inside `buyNft()`: the
    ///      marketplace is `msg.sender`, the buyer is `from`, and the payment
    ///      lands in the marketplace itself. The allowance is reduced by the
    ///      amount spent, so approving exactly 5 tokens leaves an allowance
    ///      of 0 after one purchase.
    /// @param from The wallet paying (the NFT buyer).
    /// @param to The wallet receiving (the marketplace).
    /// @param amount Amount to move, in smallest units.
    /// @return success Always true; failures revert instead of returning false.
    function transferFrom(address from, address to, uint256 amount) external returns (bool success) {
        uint256 allowed = _allowances[from][msg.sender];
        if (allowed < amount) revert InsufficientAllowance(msg.sender, allowed, amount);

        // Spend the allowance first, then move the tokens. If the balance
        // check inside _transfer fails, the whole transaction reverts and
        // the allowance deduction is rolled back with it.
        _allowances[from][msg.sender] = allowed - amount;
        _transfer(from, to, amount);
        return true;
    }

    /// @dev Shared balance-moving logic for `transfer` and `transferFrom`.
    /// @param from Sender wallet.
    /// @param to Recipient wallet; must not be the zero address.
    /// @param amount Amount to move, in smallest units.
    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert ZeroAddress();
        uint256 fromBalance = _balances[from];
        if (fromBalance < amount) revert InsufficientBalance(from, fromBalance, amount);

        _balances[from] = fromBalance - amount;
        _balances[to] += amount;

        emit Transfer(from, to, amount);
    }
}
