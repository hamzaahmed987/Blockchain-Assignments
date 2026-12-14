// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title FeeCollateralToken
/// @notice ERC-20 standing in for WETH: the collateral borrowers lock in the
///         Assignment 19 engine before minting stablecoins.
/// @dev `mint` is public so tests can hand out collateral freely. The engine
///      only ever pulls deposits with `transferFrom` and pays withdrawals
///      with `transfer`, and it does so from the proxy address, so deposits
///      made under V1 are still the engine's balance after the V2 upgrade.
contract FeeCollateralToken {
    /// @notice Emitted on every token movement, including mints.
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when `owner` allows `spender` to move `value` tokens.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice Minting or transferring to the zero address is not allowed.
    error FeeCollateralToken__ZeroAddress();

    /// @notice The account does not hold enough tokens.
    error FeeCollateralToken__InsufficientBalance();

    /// @notice The spender has not been approved for enough tokens.
    error FeeCollateralToken__InsufficientAllowance();

    /// @notice Token name shown in wallets.
    string public constant name = "Wrapped Ether (Assignment 19)";

    /// @notice Token symbol shown in wallets.
    string public constant symbol = "WETH";

    /// @notice 18 decimals, exactly like real WETH.
    uint8 public constant decimals = 18;

    /// @notice Total collateral tokens in existence.
    uint256 public totalSupply;

    /// @notice Token balance of each account.
    mapping(address account => uint256 balance) public balanceOf;

    /// @notice How much of an owner's tokens a spender may move.
    mapping(address account => mapping(address spender => uint256 amount)) public allowance;

    /// @notice Creates collateral tokens for testing.
    /// @param to Account receiving the tokens.
    /// @param amount Amount to create, in 18-decimal base units.
    function mint(address to, uint256 amount) external {
        if (to == address(0)) revert FeeCollateralToken__ZeroAddress();
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    /// @notice Moves tokens from the caller to another account.
    /// @param to Recipient of the tokens.
    /// @param amount Amount to move, in 18-decimal base units.
    /// @return True when the transfer succeeded.
    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Allows `spender` to move up to `amount` of the caller's tokens.
    /// @param spender Account being approved.
    /// @param amount Maximum amount the spender may move.
    /// @return True when the approval succeeded.
    function approve(address spender, uint256 amount) external returns (bool) {
        if (spender == address(0)) revert FeeCollateralToken__ZeroAddress();
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice Moves tokens from `from` to `to` using the caller's allowance.
    /// @param from Account whose tokens are moved.
    /// @param to Recipient of the tokens.
    /// @param amount Amount to move, in 18-decimal base units.
    /// @return True when the transfer succeeded.
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed < amount) revert FeeCollateralToken__InsufficientAllowance();
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @dev Shared transfer logic with balance and zero-address checks.
    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert FeeCollateralToken__ZeroAddress();
        if (balanceOf[from] < amount) revert FeeCollateralToken__InsufficientBalance();
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
