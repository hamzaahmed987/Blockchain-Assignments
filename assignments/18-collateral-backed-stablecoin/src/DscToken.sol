// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title DscToken
/// @notice "Decentralized Stable Coin" (DSC): the ERC-20 stablecoin of
///         Assignment 18. One DSC is designed to be worth exactly one US dollar.
/// @dev Only the owner may mint or burn, and after deployment ownership is
///      handed to {StablecoinEngine}. That is the whole monetary policy of
///      the system: new DSC can only appear when the engine has checked that
///      enough collateral backs it, and DSC only disappears when debt is
///      repaid or a position is liquidated. Users can freely transfer DSC,
///      but they can never create it themselves.
contract DscToken {
    /// @notice Emitted on every token movement, mint (from the zero address)
    ///         and burn (to the zero address), as required by ERC-20.
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when `owner` allows `spender` to move `value` tokens.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice Emitted when ownership of the token changes hands.
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    /// @notice The caller is not the owner (the engine).
    error DscToken__NotOwner();

    /// @notice Minting or transferring to the zero address is not allowed.
    error DscToken__ZeroAddress();

    /// @notice Minting or burning zero tokens makes no sense.
    error DscToken__ZeroAmount();

    /// @notice The account does not hold enough DSC for the operation.
    error DscToken__InsufficientBalance();

    /// @notice The spender has not been approved for enough DSC.
    error DscToken__InsufficientAllowance();

    /// @notice Token name shown in wallets.
    string public constant name = "Decentralized Stable Coin";

    /// @notice Token symbol shown in wallets.
    string public constant symbol = "DSC";

    /// @notice DSC uses 18 decimals, so 1 DSC = 1e18 base units = $1 of debt.
    uint8 public constant decimals = 18;

    /// @notice Total DSC in existence. Every unit is backed by collateral
    ///         locked in the engine.
    uint256 public totalSupply;

    /// @notice The only address allowed to mint and burn: the engine.
    address public owner;

    /// @notice DSC balance of each account.
    mapping(address account => uint256 balance) public balanceOf;

    /// @notice How much of an owner's DSC a spender may move.
    mapping(address account => mapping(address spender => uint256 amount)) public allowance;

    /// @notice Deploys the token with the deployer as temporary owner.
    /// @dev The deploy script immediately transfers ownership to the engine,
    ///      so the deployer keeps no minting power in the finished system.
    constructor() {
        owner = msg.sender;
        emit OwnershipTransferred(address(0), msg.sender);
    }

    /// @notice Restricts a function to the owner (the engine).
    modifier onlyOwner() {
        if (msg.sender != owner) revert DscToken__NotOwner();
        _;
    }

    /// @notice Hands mint/burn rights to a new owner (the engine).
    /// @param newOwner Address that will own the token from now on.
    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert DscToken__ZeroAddress();
        address previousOwner = owner;
        owner = newOwner;
        emit OwnershipTransferred(previousOwner, newOwner);
    }

    /// @notice Creates new DSC. Engine only: it calls this after verifying
    ///         that the borrower's health factor stays at or above 1.
    /// @param to Account receiving the newly minted DSC.
    /// @param amount Amount of DSC to create, in 18-decimal base units.
    /// @return True when the mint succeeded.
    function mint(address to, uint256 amount) external onlyOwner returns (bool) {
        if (to == address(0)) revert DscToken__ZeroAddress();
        if (amount == 0) revert DscToken__ZeroAmount();
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
        return true;
    }

    /// @notice Destroys DSC held by the caller (the engine).
    /// @dev The engine first pulls DSC from the borrower with `transferFrom`,
    ///      then burns it from its own balance, so debt and supply shrink
    ///      together and the $1 peg accounting stays exact.
    /// @param amount Amount of DSC to destroy, in 18-decimal base units.
    function burn(uint256 amount) external onlyOwner {
        if (amount == 0) revert DscToken__ZeroAmount();
        if (balanceOf[msg.sender] < amount) revert DscToken__InsufficientBalance();
        balanceOf[msg.sender] -= amount;
        totalSupply -= amount;
        emit Transfer(msg.sender, address(0), amount);
    }

    /// @notice Moves DSC from the caller to another account.
    /// @param to Recipient of the tokens.
    /// @param amount Amount to move, in 18-decimal base units.
    /// @return True when the transfer succeeded.
    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Allows `spender` to move up to `amount` of the caller's DSC.
    /// @dev Borrowers approve the engine so it can pull DSC back when they
    ///      repay debt, and liquidators approve it so it can pull the debt
    ///      they cover during a liquidation.
    /// @param spender Account being approved.
    /// @param amount Maximum amount the spender may move.
    /// @return True when the approval succeeded.
    function approve(address spender, uint256 amount) external returns (bool) {
        if (spender == address(0)) revert DscToken__ZeroAddress();
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice Moves DSC from `from` to `to` using the caller's allowance.
    /// @param from Account whose DSC is moved.
    /// @param to Recipient of the tokens.
    /// @param amount Amount to move, in 18-decimal base units.
    /// @return True when the transfer succeeded.
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed < amount) revert DscToken__InsufficientAllowance();
        // An approval of type(uint256).max is treated as unlimited and is
        // not decremented, the usual ERC-20 gas-saving convention.
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @dev Shared transfer logic with balance and zero-address checks.
    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert DscToken__ZeroAddress();
        if (balanceOf[from] < amount) revert DscToken__InsufficientBalance();
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
