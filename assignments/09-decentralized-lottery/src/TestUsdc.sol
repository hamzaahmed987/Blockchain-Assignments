// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title TestUsdc
/// @notice A testnet stand-in for USDC: an ERC-20 token with 6 decimals and a
///         public `mint` so anyone can faucet themselves entry-fee tokens.
/// @dev Real USDC uses 6 decimals (1 USDC = 1_000_000 base units), unlike the
///      18 decimals of most ERC-20 tokens, so this token mirrors that exactly.
///      The public mint exists only for testnets and local testing; a real
///      stablecoin restricts minting to its issuer.
contract TestUsdc {
    /// @notice Human-readable token name.
    string public constant name = "Test USD Coin";

    /// @notice Token ticker symbol.
    string public constant symbol = "tUSDC";

    /// @notice Number of decimal places, matching real USDC.
    uint8 public constant decimals = 6;

    /// @notice Total number of base units in existence.
    uint256 public totalSupply;

    /// @notice Token balance of each account, in base units.
    mapping(address account => uint256 balance) public balanceOf;

    /// @notice Amount each spender may still pull from an owner via
    ///         {transferFrom}. This is what the lottery relies on: a player
    ///         first approves the lottery, then the lottery pulls the fee.
    mapping(address owner => mapping(address spender => uint256 amount)) public allowance;

    /// @notice Emitted on every token movement, including minting (from zero).
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when an owner sets a spender's allowance.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice A transfer or mint targeted the zero address.
    error TestUsdc__ZeroAddress();

    /// @notice The sender tried to spend more than their balance.
    error TestUsdc__InsufficientBalance(uint256 available, uint256 required);

    /// @notice A spender tried to pull more than its remaining allowance.
    error TestUsdc__InsufficientAllowance(uint256 available, uint256 required);

    /// @notice Mints `amount` base units to the caller.
    /// @dev Public on purpose: this is the testnet faucet. On a testnet a
    ///      player calls `mint(100_000_000)` to receive 100 tUSDC, approves
    ///      the lottery, and enters. Amounts are base units, so 10 USDC is
    ///      written as 10_000_000.
    /// @param amount Number of base units to create (1 USDC = 1_000_000).
    function mint(uint256 amount) external {
        totalSupply += amount;
        balanceOf[msg.sender] += amount;
        emit Transfer(address(0), msg.sender, amount);
    }

    /// @notice Allows `spender` to pull up to `amount` base units from the caller.
    /// @param spender The account being approved (the lottery contract).
    /// @param amount Maximum base units the spender may pull.
    /// @return True when the approval was recorded.
    function approve(address spender, uint256 amount) external returns (bool) {
        if (spender == address(0)) revert TestUsdc__ZeroAddress();
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice Moves `amount` base units from the caller to `to`.
    /// @param to Recipient address.
    /// @param amount Base units to move.
    /// @return True when the transfer succeeded.
    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Moves `amount` base units from `from` to `to`, spending the
    ///         caller's allowance. The lottery calls this to collect fees.
    /// @param from Account whose tokens are pulled.
    /// @param to Recipient address.
    /// @param amount Base units to move.
    /// @return True when the transfer succeeded.
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed < amount) revert TestUsdc__InsufficientAllowance(allowed, amount);
        // An allowance of type(uint256).max is treated as unlimited and is
        // not decremented, which saves gas for repeat players.
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @dev Shared balance bookkeeping for {transfer} and {transferFrom}.
    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert TestUsdc__ZeroAddress();
        uint256 fromBalance = balanceOf[from];
        if (fromBalance < amount) revert TestUsdc__InsufficientBalance(fromBalance, amount);
        // Effects only: no external calls happen here, so there is no
        // reentrancy surface in this token.
        balanceOf[from] = fromBalance - amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
