// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title FeeStablecoin
/// @notice The dollar-pegged ERC-20 of Assignment 19. One token is one
///         dollar of debt against collateral locked in the engine.
/// @dev Only the owner may mint or burn. Ownership is given to the engine
///      *proxy* address, not to an implementation contract. That detail is
///      what makes the UUPS upgrade in this assignment seamless: when the
///      proxy is pointed at FeeEngineV2, the token still sees the same
///      caller (the proxy) and minting keeps working with no token change.
contract FeeStablecoin {
    /// @notice Emitted on every token movement, mint and burn.
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when `owner` allows `spender` to move `value` tokens.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice Emitted when ownership changes hands.
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    /// @notice The caller is not the owner (the engine proxy).
    error FeeStablecoin__NotOwner();

    /// @notice Minting or transferring to the zero address is not allowed.
    error FeeStablecoin__ZeroAddress();

    /// @notice Minting or burning zero tokens makes no sense.
    error FeeStablecoin__ZeroAmount();

    /// @notice The account does not hold enough tokens for the operation.
    error FeeStablecoin__InsufficientBalance();

    /// @notice The spender has not been approved for enough tokens.
    error FeeStablecoin__InsufficientAllowance();

    /// @notice Token name shown in wallets.
    string public constant name = "Fee Stablecoin";

    /// @notice Token symbol shown in wallets.
    string public constant symbol = "FSC";

    /// @notice 18 decimals, so 1 FSC = 1e18 base units = $1 of debt. The
    ///         flat minting fee in V2 is therefore exactly 1e18 units.
    uint8 public constant decimals = 18;

    /// @notice Total stablecoins in existence, all backed by collateral.
    uint256 public totalSupply;

    /// @notice The only address allowed to mint and burn: the engine proxy.
    address public owner;

    /// @notice Token balance of each account.
    mapping(address account => uint256 balance) public balanceOf;

    /// @notice How much of an owner's tokens a spender may move.
    mapping(address account => mapping(address spender => uint256 amount)) public allowance;

    /// @notice Deploys the token with the deployer as temporary owner.
    constructor() {
        owner = msg.sender;
        emit OwnershipTransferred(address(0), msg.sender);
    }

    /// @notice Restricts a function to the owner (the engine proxy).
    modifier onlyOwner() {
        if (msg.sender != owner) revert FeeStablecoin__NotOwner();
        _;
    }

    /// @notice Hands mint/burn rights to the engine proxy.
    /// @param newOwner Address that will own the token from now on.
    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert FeeStablecoin__ZeroAddress();
        address previousOwner = owner;
        owner = newOwner;
        emit OwnershipTransferred(previousOwner, newOwner);
    }

    /// @notice Creates new stablecoins. Engine proxy only.
    /// @dev In V2 the engine calls this twice per mint: once for the
    ///      borrower's amount and once for the $1 fee paid to the treasury.
    /// @param to Account receiving the newly minted tokens.
    /// @param amount Amount to create, in 18-decimal base units.
    /// @return True when the mint succeeded.
    function mint(address to, uint256 amount) external onlyOwner returns (bool) {
        if (to == address(0)) revert FeeStablecoin__ZeroAddress();
        if (amount == 0) revert FeeStablecoin__ZeroAmount();
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
        return true;
    }

    /// @notice Destroys tokens held by the caller (the engine proxy), which
    ///         first pulls them from the borrower with `transferFrom`.
    /// @param amount Amount to destroy, in 18-decimal base units.
    function burn(uint256 amount) external onlyOwner {
        if (amount == 0) revert FeeStablecoin__ZeroAmount();
        if (balanceOf[msg.sender] < amount) revert FeeStablecoin__InsufficientBalance();
        balanceOf[msg.sender] -= amount;
        totalSupply -= amount;
        emit Transfer(msg.sender, address(0), amount);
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
        if (spender == address(0)) revert FeeStablecoin__ZeroAddress();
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
        if (allowed < amount) revert FeeStablecoin__InsufficientAllowance();
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @dev Shared transfer logic with balance and zero-address checks.
    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert FeeStablecoin__ZeroAddress();
        if (balanceOf[from] < amount) revert FeeStablecoin__InsufficientBalance();
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
