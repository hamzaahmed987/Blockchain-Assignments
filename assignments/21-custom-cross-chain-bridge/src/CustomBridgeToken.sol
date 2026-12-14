// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title CustomBridgeToken
/// @notice The ERC-20 that travels over the hand-built bridge in Assignment
///         21. One instance lives on the source chain next to
///         {SourceBridge}, which burns tokens as they enter the bridge, and
///         one lives on the destination chain next to {DestinationBridge},
///         which mints them as they arrive. Supply across both chains is
///         conserved: nothing is minted on the destination side that was not
///         burned on the source side first.
/// @dev Mint and burn are reserved for the chain's bridge contract, set once
///      by the owner after deployment. Users can transfer freely but can
///      never create or destroy tokens themselves, which is what stops
///      anyone from inflating the destination-side supply.
contract CustomBridgeToken {
    /// @notice Emitted on every token movement, mint and burn.
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when `owner` allows `spender` to move `value` tokens.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice Emitted when the authorized bridge contract is set.
    event BridgeSet(address indexed bridge);

    /// @notice The caller is not the token owner.
    error CustomBridgeToken__NotOwner();

    /// @notice The caller is not the authorized bridge contract.
    error CustomBridgeToken__NotBridge();

    /// @notice Minting or transferring to the zero address is not allowed.
    error CustomBridgeToken__ZeroAddress();

    /// @notice The account does not hold enough tokens.
    error CustomBridgeToken__InsufficientBalance();

    /// @notice The spender has not been approved for enough tokens.
    error CustomBridgeToken__InsufficientAllowance();

    /// @notice Token name shown in wallets.
    string public constant name = "Custom Bridge Token";

    /// @notice Token symbol shown in wallets.
    string public constant symbol = "XBT";

    /// @notice 18 decimals, so 100 tokens = 100e18 base units.
    uint8 public constant decimals = 18;

    /// @notice Total tokens in existence on this chain.
    uint256 public totalSupply;

    /// @notice Administrator who sets the authorized bridge contract.
    address public owner;

    /// @notice The only contract allowed to mint and burn on this chain.
    address public bridge;

    /// @notice Token balance of each account.
    mapping(address account => uint256 balance) public balanceOf;

    /// @notice How much of an owner's tokens a spender may move.
    mapping(address account => mapping(address spender => uint256 amount)) public allowance;

    /// @notice Deploys the token with the deployer as administrator.
    constructor() {
        owner = msg.sender;
    }

    /// @notice Restricts a function to the token administrator.
    modifier onlyOwner() {
        if (msg.sender != owner) revert CustomBridgeToken__NotOwner();
        _;
    }

    /// @notice Restricts a function to the authorized bridge contract.
    modifier onlyBridge() {
        if (msg.sender != bridge) revert CustomBridgeToken__NotBridge();
        _;
    }

    /// @notice Sets the bridge contract allowed to mint and burn.
    /// @dev Called once after deploying the chain's bridge: {SourceBridge}
    ///      on the source chain, {DestinationBridge} on the destination.
    /// @param bridgeAddress Address of the bridge contract on this chain.
    function setBridge(address bridgeAddress) external onlyOwner {
        if (bridgeAddress == address(0)) revert CustomBridgeToken__ZeroAddress();
        bridge = bridgeAddress;
        emit BridgeSet(bridgeAddress);
    }

    /// @notice Creates tokens. Bridge only: the destination bridge calls this
    ///         when the relayer presents a valid source-chain burn.
    /// @param to Recipient of the bridged tokens.
    /// @param amount Amount to create, in 18-decimal base units.
    function mint(address to, uint256 amount) external onlyBridge {
        if (to == address(0)) revert CustomBridgeToken__ZeroAddress();
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    /// @notice Destroys tokens. Bridge only: the source bridge calls this as
    ///         a user enters the bridge, so the tokens leave this chain's
    ///         supply before their copies are minted on the other side.
    /// @param from Account whose tokens are destroyed (the bridging user).
    /// @param amount Amount to destroy, in 18-decimal base units.
    function burn(address from, uint256 amount) external onlyBridge {
        if (balanceOf[from] < amount) revert CustomBridgeToken__InsufficientBalance();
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
    /// @param spender Account being approved.
    /// @param amount Maximum amount the spender may move.
    /// @return True when the approval succeeded.
    function approve(address spender, uint256 amount) external returns (bool) {
        if (spender == address(0)) revert CustomBridgeToken__ZeroAddress();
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
        if (allowed < amount) revert CustomBridgeToken__InsufficientAllowance();
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @dev Shared transfer logic with balance and zero-address checks.
    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert CustomBridgeToken__ZeroAddress();
        if (balanceOf[from] < amount) revert CustomBridgeToken__InsufficientBalance();
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
