// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title CcipBridgeToken
/// @notice The ERC-20 that travels over the CCIP bridge in Assignment 20.
///         One instance lives on the source chain and one on the destination
///         chain; bridging burns on the source side and mints on the
///         destination side, so total supply across both chains is conserved.
/// @dev Minting and burning are role-gated instead of owner-only, because in
///      a real CCIP deployment those powers belong to the token pool
///      contracts Chainlink's network operates with, not to a person. The
///      owner grants the minter role to the receiver-side pool (here, the
///      {CcipTokenReceiver}) and the burner role to the sender-side pool
///      (here, the {MockCcipRouter} in tests), and can revoke them.
contract CcipBridgeToken {
    /// @notice Emitted on every token movement, mint and burn.
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when `owner` allows `spender` to move `value` tokens.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice Emitted when the minter role is granted or revoked.
    event MinterSet(address indexed account, bool allowed);

    /// @notice Emitted when the burner role is granted or revoked.
    event BurnerSet(address indexed account, bool allowed);

    /// @notice The caller is not the token owner.
    error CcipBridgeToken__NotOwner();

    /// @notice The caller does not hold the minter role.
    error CcipBridgeToken__NotMinter();

    /// @notice The caller does not hold the burner role.
    error CcipBridgeToken__NotBurner();

    /// @notice Minting or transferring to the zero address is not allowed.
    error CcipBridgeToken__ZeroAddress();

    /// @notice The account does not hold enough tokens.
    error CcipBridgeToken__InsufficientBalance();

    /// @notice The spender has not been approved for enough tokens.
    error CcipBridgeToken__InsufficientAllowance();

    /// @notice Token name shown in wallets.
    string public constant name = "CCIP Bridge Token";

    /// @notice Token symbol shown in wallets.
    string public constant symbol = "CBT";

    /// @notice 18 decimals, so 100 tokens = 100e18 base units.
    uint8 public constant decimals = 18;

    /// @notice Total tokens in existence on this chain.
    uint256 public totalSupply;

    /// @notice Administrator who grants and revokes the bridge roles.
    address public owner;

    /// @notice Token balance of each account.
    mapping(address account => uint256 balance) public balanceOf;

    /// @notice How much of an owner's tokens a spender may move.
    mapping(address account => mapping(address spender => uint256 amount)) public allowance;

    /// @notice Accounts allowed to mint (the destination-side bridge/pool).
    mapping(address account => bool allowed) public isMinter;

    /// @notice Accounts allowed to burn (the source-side bridge/pool).
    mapping(address account => bool allowed) public isBurner;

    /// @notice Deploys the token with the deployer as administrator.
    constructor() {
        owner = msg.sender;
    }

    /// @notice Restricts a function to the token administrator.
    modifier onlyOwner() {
        if (msg.sender != owner) revert CcipBridgeToken__NotOwner();
        _;
    }

    /// @notice Grants or revokes the minter role.
    /// @param account Account whose role changes.
    /// @param allowed True to grant, false to revoke.
    function setMinter(address account, bool allowed) external onlyOwner {
        if (account == address(0)) revert CcipBridgeToken__ZeroAddress();
        isMinter[account] = allowed;
        emit MinterSet(account, allowed);
    }

    /// @notice Grants or revokes the burner role.
    /// @param account Account whose role changes.
    /// @param allowed True to grant, false to revoke.
    function setBurner(address account, bool allowed) external onlyOwner {
        if (account == address(0)) revert CcipBridgeToken__ZeroAddress();
        isBurner[account] = allowed;
        emit BurnerSet(account, allowed);
    }

    /// @notice Creates tokens on the destination chain when a CCIP message
    ///         arrives. Minter role only.
    /// @param to Recipient of the bridged tokens.
    /// @param amount Amount to create, in 18-decimal base units.
    function mint(address to, uint256 amount) external {
        if (!isMinter[msg.sender]) revert CcipBridgeToken__NotMinter();
        if (to == address(0)) revert CcipBridgeToken__ZeroAddress();
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    /// @notice Destroys tokens on the source chain as they enter the bridge.
    ///         Burner role only.
    /// @param from Account whose tokens are destroyed (the router/pool,
    ///        which has just pulled them from the sender contract).
    /// @param amount Amount to destroy, in 18-decimal base units.
    function burn(address from, uint256 amount) external {
        if (!isBurner[msg.sender]) revert CcipBridgeToken__NotBurner();
        if (balanceOf[from] < amount) revert CcipBridgeToken__InsufficientBalance();
        balanceOf[from] -= amount;
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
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
    /// @dev Users approve the sender contract, which in turn approves the
    ///      CCIP router to pull the tokens into the bridge.
    /// @param spender Account being approved.
    /// @param amount Maximum amount the spender may move.
    /// @return True when the approval succeeded.
    function approve(address spender, uint256 amount) external returns (bool) {
        if (spender == address(0)) revert CcipBridgeToken__ZeroAddress();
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
        if (allowed < amount) revert CcipBridgeToken__InsufficientAllowance();
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @dev Shared transfer logic with balance and zero-address checks.
    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert CcipBridgeToken__ZeroAddress();
        if (balanceOf[from] < amount) revert CcipBridgeToken__InsufficientBalance();
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
