// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title WrappedEther
/// @notice Wrapped Ether (WETH): an ERC-20 token backed 1:1 by ETH held in
///         this contract, modelled on the canonical WETH9 contract.
/// @dev Why wrap ETH at all? ETH is the native currency of Ethereum and
///      predates the ERC-20 standard, so it does not implement the ERC-20
///      interface (`transfer`, `approve`, `balanceOf`, …) that DeFi
///      protocols are built around. A decentralised exchange, for example,
///      wants to treat every asset in a trading pair identically; it cannot
///      do that if one side is ETH and the other is an ERC-20 token.
///
///      WETH solves this by custody: send ETH in and receive an equal amount
///      of ERC-20 WETH; burn WETH and receive the ETH back. The exchange
///      rate is always exactly 1:1, enforced by the contract holding one wei
///      of ETH for every wei of WETH in circulation. `totalSupply` therefore
///      simply reports this contract's ETH balance, as in WETH9.
contract WrappedEther {
    /// @notice Emitted when ETH is wrapped into WETH.
    /// @param dst The account credited with the newly minted WETH.
    /// @param wad The amount wrapped, in wei (1 WETH = 10^18 wei-units).
    event Deposit(address indexed dst, uint256 wad);

    /// @notice Emitted when WETH is unwrapped back into ETH.
    /// @param src The account whose WETH was burned.
    /// @param wad The amount unwrapped, in wei.
    event Withdrawal(address indexed src, uint256 wad);

    /// @notice ERC-20: emitted on every token movement, including minting
    ///         (from the zero address) and burning (to the zero address).
    /// @param src The account the tokens left.
    /// @param dst The account the tokens arrived at.
    /// @param wad The amount moved, in wei-units.
    event Transfer(address indexed src, address indexed dst, uint256 wad);

    /// @notice ERC-20: emitted when a spender's allowance is set.
    /// @param src The token owner granting the allowance.
    /// @param spender The account allowed to spend on the owner's behalf.
    /// @param wad The new allowance, in wei-units.
    event Approval(address indexed src, address indexed spender, uint256 wad);

    /// @notice Thrown when withdrawing or transferring more WETH than the
    ///         account holds.
    /// @param account The account with insufficient balance.
    /// @param requested The amount that was asked for.
    /// @param available The account's actual balance.
    error InsufficientBalance(address account, uint256 requested, uint256 available);

    /// @notice Thrown when `transferFrom` exceeds the spender's allowance.
    /// @param spender The account trying to spend.
    /// @param requested The amount that was asked for.
    /// @param available The remaining allowance.
    error InsufficientAllowance(address spender, uint256 requested, uint256 available);

    /// @notice Thrown when tokens would be sent to the zero address, where
    ///         they would be unrecoverable while their ETH stayed locked.
    error TransferToZeroAddress();

    /// @notice Thrown when the ETH payout in {withdraw} fails. The whole
    ///         withdrawal reverts, so the burned WETH is restored.
    error EtherTransferFailed();

    /// @notice ERC-20 token name.
    string public constant name = "Wrapped Ether";

    /// @notice ERC-20 token symbol.
    string public constant symbol = "WETH";

    /// @notice ERC-20 decimals: 18, matching ETH's wei denomination, so
    ///         1 ETH wraps into exactly 1.0 WETH (10^18 base units).
    uint8 public constant decimals = 18;

    /// @notice WETH balance of each account, in wei-units.
    mapping(address => uint256) public balanceOf;

    /// @notice ERC-20 allowance: `allowance[owner][spender]` is how much of
    ///         the owner's WETH the spender may still move with
    ///         {transferFrom}.
    mapping(address => mapping(address => uint256)) public allowance;

    /// @notice Wraps the ETH sent with this call into WETH for the caller.
    /// @dev Minting is just a balance increase: the ETH backing the new WETH
    ///      arrived with the call and stays in this contract until someone
    ///      unwraps. There is no separate supply counter to keep in sync
    ///      because {totalSupply} reads the ETH balance directly.
    function deposit() public payable {
        balanceOf[msg.sender] += msg.value;
        emit Deposit(msg.sender, msg.value);
        emit Transfer(address(0), msg.sender, msg.value);
    }

    /// @notice Plain ETH transfers wrap automatically.
    /// @dev Sending ETH to this contract with no call data is treated as a
    ///      deposit, exactly as in WETH9, so wallets and contracts can wrap
    ///      with a simple transfer.
    receive() external payable {
        deposit();
    }

    /// @notice Burns `wad` of the caller's WETH and returns the same amount
    ///         of ETH.
    /// @dev Follows checks-effects-interactions: the balance is reduced
    ///      *before* the ETH is sent. That ordering matters because sending
    ///      ETH with `call` hands control to the recipient, which could try
    ///      to re-enter `withdraw` — but by then its balance already
    ///      reflects the withdrawal, so it cannot withdraw the same WETH
    ///      twice. `call` (forwarding all gas) is used instead of
    ///      `transfer` so contract wallets with non-trivial receive logic
    ///      can still unwrap.
    /// @param wad The amount of WETH to unwrap, in wei-units.
    function withdraw(uint256 wad) external {
        // Checks: the caller must actually hold the WETH being burned.
        uint256 balance = balanceOf[msg.sender];
        if (balance < wad) revert InsufficientBalance(msg.sender, wad, balance);

        // Effects: burn first, so re-entry sees the updated balance.
        balanceOf[msg.sender] = balance - wad;
        emit Withdrawal(msg.sender, wad);
        emit Transfer(msg.sender, address(0), wad);

        // Interactions: pay out the ETH last. If the payout fails the whole
        // transaction reverts and the burn above is undone.
        (bool success,) = msg.sender.call{value: wad}("");
        if (!success) revert EtherTransferFailed();
    }

    /// @notice Total WETH in circulation.
    /// @dev Defined as this contract's ETH balance: every wei of WETH was
    ///      minted against a wei of ETH deposited here, and unwrapping burns
    ///      WETH and ETH out together, so the two figures are always equal.
    /// @return The total supply, in wei-units.
    function totalSupply() external view returns (uint256) {
        return address(this).balance;
    }

    /// @notice ERC-20: moves `wad` WETH from the caller to `dst`.
    /// @param dst The recipient. Must not be the zero address.
    /// @param wad The amount to move, in wei-units.
    /// @return True on success, as ERC-20 requires.
    function transfer(address dst, uint256 wad) external returns (bool) {
        return _transfer(msg.sender, dst, wad);
    }

    /// @notice ERC-20: allows `spender` to move up to `wad` of the caller's
    ///         WETH with {transferFrom}.
    /// @dev Approving `type(uint256).max` is the conventional "unlimited"
    ///      approval; {transferFrom} does not decrement a max allowance.
    /// @param spender The account being authorised.
    /// @param wad The allowance to set, in wei-units.
    /// @return True on success, as ERC-20 requires.
    function approve(address spender, uint256 wad) external returns (bool) {
        allowance[msg.sender][spender] = wad;
        emit Approval(msg.sender, spender, wad);
        return true;
    }

    /// @notice ERC-20: moves `wad` WETH from `src` to `dst`, spending the
    ///         caller's allowance over `src`'s tokens.
    /// @param src The account the tokens leave.
    /// @param dst The recipient. Must not be the zero address.
    /// @param wad The amount to move, in wei-units.
    /// @return True on success, as ERC-20 requires.
    function transferFrom(address src, address dst, uint256 wad) external returns (bool) {
        // The owner moving their own tokens needs no allowance.
        if (src != msg.sender) {
            uint256 allowed = allowance[src][msg.sender];
            if (allowed < wad) revert InsufficientAllowance(msg.sender, wad, allowed);
            // A max allowance means "unlimited" and is never decremented,
            // saving gas and matching WETH9/ERC-20 convention.
            if (allowed != type(uint256).max) {
                allowance[src][msg.sender] = allowed - wad;
            }
        }
        return _transfer(src, dst, wad);
    }

    /// @dev Shared transfer logic for {transfer} and {transferFrom}.
    /// @param src The account the tokens leave.
    /// @param dst The recipient.
    /// @param wad The amount to move, in wei-units.
    /// @return Always true; failures revert instead.
    function _transfer(address src, address dst, uint256 wad) internal returns (bool) {
        if (dst == address(0)) revert TransferToZeroAddress();
        uint256 balance = balanceOf[src];
        if (balance < wad) revert InsufficientBalance(src, wad, balance);

        balanceOf[src] = balance - wad;
        balanceOf[dst] += wad;
        emit Transfer(src, dst, wad);
        return true;
    }
}
