// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title HamzaToken
/// @notice A complete ERC-20 token written from scratch: balances, transfers,
///         and the approve/transferFrom allowance flow.
/// @dev ERC-20 (EIP-20) is the standard interface for fungible tokens — units
///      that are interchangeable, like currency. Wallets, exchanges, and
///      other contracts all speak this interface, so implementing it exactly
///      (function signatures, events, return values) is what makes a token
///      usable across the ecosystem. Amounts are integers in the smallest
///      unit; `decimals` only tells interfaces where to place the decimal
///      point when displaying them.
contract HamzaToken {
    /// @notice Thrown when a transfer or approval involves the zero address.
    /// @dev The zero address has no known private key, so tokens sent there
    ///      would be lost forever; rejecting it catches a common mistake.
    error HamzaToken__ZeroAddress();

    /// @notice Thrown when an account tries to spend more than it holds.
    /// @param account The account whose balance is too low.
    /// @param balance Its current balance.
    /// @param amount The amount it tried to spend.
    error HamzaToken__InsufficientBalance(address account, uint256 balance, uint256 amount);

    /// @notice Thrown when a spender exceeds the allowance it was granted.
    /// @param spender The account trying to spend.
    /// @param allowance The remaining allowance from the owner.
    /// @param amount The amount it tried to spend.
    error HamzaToken__InsufficientAllowance(address spender, uint256 allowance, uint256 amount);

    /// @notice Emitted on every token movement, including the initial mint
    ///         (where `from` is the zero address).
    /// @param from The sending account.
    /// @param to The receiving account.
    /// @param amount The amount moved, in the smallest unit.
    event Transfer(address indexed from, address indexed to, uint256 amount);

    /// @notice Emitted when an owner sets a spender's allowance.
    /// @param owner The account granting the allowance.
    /// @param spender The account allowed to spend.
    /// @param amount The new total allowance, in the smallest unit.
    event Approval(address indexed owner, address indexed spender, uint256 amount);

    /// @notice Human-readable token name, shown by wallets.
    string public name = "Hamza Token";

    /// @notice Short ticker symbol, shown by wallets and exchanges.
    string public symbol = "HAMZA";

    /// @notice Decimal places for display: 1 HAMZA = 10^18 smallest units.
    /// @dev 18 matches ETH/wei, so token amounts use the same mental model
    ///      as ether amounts in Solidity (`1 ether` of units = 1 token).
    uint8 public decimals = 18;

    /// @notice Total number of tokens in existence, in the smallest unit.
    /// @dev Fixed at deployment: this token has no mint or burn function,
    ///      so supply never changes after the constructor runs.
    uint256 public totalSupply;

    /// @notice Token balance of each account, in the smallest unit.
    /// @dev A public mapping generates a `balanceOf(address)` getter, which
    ///      is exactly the function the ERC-20 standard requires.
    mapping(address account => uint256 balance) public balanceOf;

    /// @notice How much each spender may still move on each owner's behalf.
    /// @dev A nested public mapping generates the standard
    ///      `allowance(owner, spender)` getter.
    mapping(address owner => mapping(address spender => uint256 amount)) public allowance;

    /// @notice Creates the token and mints the whole initial supply to the
    ///         deployer.
    /// @dev Minting is a transfer from the zero address, so indexers and
    ///      wallets reconstruct balances correctly from the `Transfer`
    ///      event alone.
    /// @param initialSupply Amount to mint, in the smallest unit
    ///        (for example `1_000_000 ether` for one million HAMZA).
    constructor(uint256 initialSupply) {
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;
        emit Transfer(address(0), msg.sender, initialSupply);
    }

    /// @notice Moves tokens from the caller to another account.
    /// @param to The receiving account; must not be the zero address.
    /// @param amount Amount to move, in the smallest unit.
    /// @return True when the transfer succeeds (reverts otherwise).
    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Allows `spender` to move up to `amount` of the caller's
    ///         tokens using {transferFrom}.
    /// @dev This sets the allowance to exactly `amount`, replacing any
    ///      previous value rather than adding to it. Approving is how a
    ///      user authorizes a contract (for example an exchange or a
    ///      marketplace) to pull tokens, since contracts cannot take tokens
    ///      from a wallet uninvited.
    /// @param spender The account being authorized; not the zero address.
    /// @param amount The total allowance to grant, in the smallest unit.
    /// @return True when the approval succeeds (reverts otherwise).
    function approve(address spender, uint256 amount) external returns (bool) {
        if (spender == address(0)) {
            revert HamzaToken__ZeroAddress();
        }
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice Moves tokens from `from` to `to`, spending the caller's
    ///         allowance.
    /// @dev The allowance is checked and decreased before the transfer, so
    ///      a spender can never move more in total than it was approved
    ///      for. An allowance of `type(uint256).max` is treated as infinite
    ///      and is not decreased — a widely used convention that saves gas
    ///      on repeat interactions with trusted contracts.
    /// @param from The account whose tokens move; it must have approved the
    ///        caller for at least `amount`.
    /// @param to The receiving account; must not be the zero address.
    /// @param amount Amount to move, in the smallest unit.
    /// @return True when the transfer succeeds (reverts otherwise).
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 currentAllowance = allowance[from][msg.sender];
        if (currentAllowance != type(uint256).max) {
            if (currentAllowance < amount) {
                revert HamzaToken__InsufficientAllowance(msg.sender, currentAllowance, amount);
            }
            // Decrease first (effects before interactions): even if a later
            // step re-entered, the allowance could not be spent twice.
            allowance[from][msg.sender] = currentAllowance - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @dev Shared transfer logic for {transfer} and {transferFrom}.
    ///      Validates the addresses and the sender's balance, then updates
    ///      both balances. Solidity 0.8 checked arithmetic makes overflow
    ///      of the recipient balance revert automatically.
    /// @param from The sending account.
    /// @param to The receiving account.
    /// @param amount Amount to move, in the smallest unit.
    function _transfer(address from, address to, uint256 amount) internal {
        if (from == address(0) || to == address(0)) {
            revert HamzaToken__ZeroAddress();
        }
        uint256 fromBalance = balanceOf[from];
        if (fromBalance < amount) {
            revert HamzaToken__InsufficientBalance(from, fromBalance, amount);
        }
        balanceOf[from] = fromBalance - amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
