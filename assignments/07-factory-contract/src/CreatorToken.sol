// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title CreatorToken
/// @notice A creator's own ERC-20 currency, deployed by the ProjectFactory
///         (Assignment 7).
/// @dev Every project created through the factory gets its own token with its
///      own name, symbol and initial supply. The whole initial supply is
///      minted to the project's creator at deployment, so the creator can
///      distribute tokens to their community, who then spend them in that
///      project's marketplace. This is a complete, self-contained ERC-20.
contract CreatorToken {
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

    /// @notice Emitted whenever tokens move; `from` is zero on mint.
    /// @param from Sender, or the zero address when tokens are created.
    /// @param to Recipient.
    /// @param value Amount moved, in smallest units.
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when an owner sets a spender's allowance.
    /// @param owner The token holder granting the allowance.
    /// @param spender The address allowed to spend on the owner's behalf.
    /// @param value The new total allowance.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice Human-readable token name chosen by the creator.
    string public name;

    /// @notice Short token ticker chosen by the creator.
    string public symbol;

    /// @notice Decimal places: 1 token = 1e18 smallest units.
    uint8 public constant decimals = 18;

    /// @notice Total tokens in existence.
    uint256 public totalSupply;

    /// @notice The project creator: receives the initial supply and is the
    ///         only address allowed to mint more.
    address public owner;

    /// @dev account => token balance in smallest units.
    mapping(address account => uint256 balance) private _balances;

    /// @dev owner => spender => amount the spender may still move. The
    ///      project's marketplace spends this allowance on each NFT sale.
    mapping(address owner => mapping(address spender => uint256 amount)) private _allowances;

    /// @notice Creates the token and mints the full initial supply to the creator.
    /// @dev The creator is passed explicitly instead of using `msg.sender`,
    ///      because the factory deploys this contract: without the parameter,
    ///      the supply would land in the factory instead of with the creator.
    /// @param name_ Token name, e.g. "Hamza Coin".
    /// @param symbol_ Token symbol, e.g. "HMZ".
    /// @param initialSupply_ Supply minted to the creator, in smallest units
    ///        (1,000,000 tokens is written `1_000_000e18`).
    /// @param creator_ The project creator receiving the supply and ownership.
    constructor(string memory name_, string memory symbol_, uint256 initialSupply_, address creator_) {
        if (creator_ == address(0)) revert ZeroAddress();
        name = name_;
        symbol = symbol_;
        owner = creator_;
        totalSupply = initialSupply_;
        _balances[creator_] = initialSupply_;
        emit Transfer(address(0), creator_, initialSupply_);
    }

    /// @notice Mints additional tokens to `to`. Only the creator can mint.
    /// @param to Recipient of the new tokens.
    /// @param amount Amount to mint, in smallest units.
    function mint(address to, uint256 amount) external {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        if (to == address(0)) revert ZeroAddress();
        totalSupply += amount;
        _balances[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    /// @notice Returns the token balance of `account`.
    /// @param account The wallet to look up.
    /// @return balance Balance in smallest units.
    function balanceOf(address account) external view returns (uint256 balance) {
        return _balances[account];
    }

    /// @notice Returns how much `spender` may still move for `owner_`.
    /// @param owner_ The token holder who granted the allowance.
    /// @param spender The address allowed to spend.
    /// @return remaining The unused allowance in smallest units.
    function allowance(address owner_, address spender) external view returns (uint256 remaining) {
        return _allowances[owner_][spender];
    }

    /// @notice Moves `amount` of the caller's own tokens to `to`.
    /// @param to Recipient wallet.
    /// @param amount Amount to send, in smallest units.
    /// @return success Always true; failures revert instead.
    function transfer(address to, uint256 amount) external returns (bool success) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Approves `spender` to move up to `amount` of the caller's tokens.
    /// @dev A buyer calls this with the project's marketplace address and the
    ///      NFT price before calling `buyNft()`.
    /// @param spender The address allowed to spend (the marketplace).
    /// @param amount Maximum amount the spender may move, in smallest units.
    /// @return success Always true; failures revert instead.
    function approve(address spender, uint256 amount) external returns (bool success) {
        if (spender == address(0)) revert ZeroAddress();
        _allowances[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice Moves `amount` from `from` to `to`, spending the caller's allowance.
    /// @dev The marketplace calls this inside `buyNft()` to pull the price
    ///      from the buyer. The allowance falls by the amount spent.
    /// @param from The wallet paying (the NFT buyer).
    /// @param to The wallet receiving (the marketplace).
    /// @param amount Amount to move, in smallest units.
    /// @return success Always true; failures revert instead.
    function transferFrom(address from, address to, uint256 amount) external returns (bool success) {
        uint256 allowed = _allowances[from][msg.sender];
        if (allowed < amount) revert InsufficientAllowance(msg.sender, allowed, amount);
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
