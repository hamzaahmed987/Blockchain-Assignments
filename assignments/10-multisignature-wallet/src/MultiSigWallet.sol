// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title MultiSigWallet
/// @notice A 2-of-3 multisignature wallet: three owners share control of the
///         funds, and no transaction moves until at least two of them agree.
/// @dev The flow is submit -> confirm -> execute. Any owner may propose a
///      transaction (a target address, an ETH value, and optional calldata
///      for contract calls). Each owner confirms at most once, a confirmation
///      can be revoked before execution, and execution requires the
///      threshold of 2 distinct confirmations. The transaction is marked
///      executed BEFORE the external call is made, so even if the recipient
///      is a contract that calls back into this wallet, the same transaction
///      can never run twice. This removes the single-key risk of an ordinary
///      wallet: one lost or stolen key cannot move the funds, and one lost
///      key does not lock them either, because the other two owners suffice.
contract MultiSigWallet {
    /// @notice Number of distinct owner confirmations required to execute.
    uint256 public constant THRESHOLD = 2;

    /// @notice The three owner addresses, in the order given at deployment.
    address[] public owners;

    /// @notice Quick membership check used by the onlyOwner guard.
    mapping(address account => bool isOwnerAccount) public isOwner;

    /// @notice One proposed transaction.
    /// @dev `data` is the calldata for contract interactions; it is empty
    ///      for a plain ETH payment. `numConfirmations` is kept in step with
    ///      the {isConfirmed} mapping so the threshold check is O(1).
    struct Transaction {
        address to;
        uint256 value;
        bytes data;
        bool executed;
        uint256 numConfirmations;
    }

    /// @notice Every transaction ever submitted, by index.
    Transaction[] public transactions;

    /// @notice Whether a given owner has confirmed a given transaction.
    /// @dev Keyed by transaction index first, then owner. This mapping is
    ///      what makes "the same owner confirming twice" impossible to count
    ///      twice: the second confirmation finds `true` already stored.
    mapping(uint256 txIndex => mapping(address owner => bool confirmed)) public isConfirmed;

    /// @notice Emitted when the wallet receives ETH.
    event Deposit(address indexed sender, uint256 amount, uint256 balance);

    /// @notice Emitted when an owner proposes a transaction.
    event TransactionSubmitted(
        address indexed owner, uint256 indexed txIndex, address indexed to, uint256 value, bytes data
    );

    /// @notice Emitted when an owner confirms a transaction.
    event TransactionConfirmed(address indexed owner, uint256 indexed txIndex);

    /// @notice Emitted when an owner revokes their confirmation.
    event TransactionRevoked(address indexed owner, uint256 indexed txIndex);

    /// @notice Emitted when a transaction is executed.
    event TransactionExecuted(address indexed owner, uint256 indexed txIndex);

    /// @notice Caller is not one of the three owners.
    error MultiSigWallet__NotOwner();

    /// @notice An owner address was zero or repeated at deployment.
    error MultiSigWallet__InvalidOwner();

    /// @notice The transaction index does not exist.
    error MultiSigWallet__TxDoesNotExist(uint256 txIndex);

    /// @notice The transaction has already been executed.
    error MultiSigWallet__TxAlreadyExecuted(uint256 txIndex);

    /// @notice The owner has already confirmed this transaction.
    error MultiSigWallet__TxAlreadyConfirmed(uint256 txIndex);

    /// @notice The owner has not confirmed this transaction, so there is
    ///         nothing to revoke.
    error MultiSigWallet__TxNotConfirmed(uint256 txIndex);

    /// @notice Fewer than {THRESHOLD} confirmations, so execution is refused.
    error MultiSigWallet__NotEnoughConfirmations(uint256 txIndex, uint256 confirmations);

    /// @notice The external call made during execution failed. The whole
    ///         execution reverts, leaving the transaction un-executed so it
    ///         can be retried once the cause is fixed.
    error MultiSigWallet__ExecutionFailed(uint256 txIndex);

    /// @dev Restricts a function to the three owners.
    modifier onlyOwner() {
        if (!isOwner[msg.sender]) revert MultiSigWallet__NotOwner();
        _;
    }

    /// @dev Reverts unless `txIndex` refers to a submitted transaction.
    modifier txExists(uint256 txIndex) {
        if (txIndex >= transactions.length) revert MultiSigWallet__TxDoesNotExist(txIndex);
        _;
    }

    /// @dev Reverts if the transaction has already been executed.
    modifier notExecuted(uint256 txIndex) {
        if (transactions[txIndex].executed) revert MultiSigWallet__TxAlreadyExecuted(txIndex);
        _;
    }

    /// @notice Creates the wallet with exactly three distinct owners.
    /// @dev Distinctness is enforced because a repeated owner would quietly
    ///      turn the 2-of-3 wallet into a 1-of-1 wallet for that person:
    ///      they could submit and "confirm twice" under two slots. The
    ///      {isConfirmed} mapping keys on address, so a duplicate could not
    ///      actually double-confirm, but rejecting it at deployment keeps
    ///      the security model exactly as advertised.
    /// @param owner1 First owner address.
    /// @param owner2 Second owner address.
    /// @param owner3 Third owner address.
    constructor(address owner1, address owner2, address owner3) {
        address[3] memory initialOwners = [owner1, owner2, owner3];
        for (uint256 i = 0; i < initialOwners.length; i++) {
            address owner = initialOwners[i];
            if (owner == address(0) || isOwner[owner]) revert MultiSigWallet__InvalidOwner();
            isOwner[owner] = true;
            owners.push(owner);
        }
    }

    /// @notice Accepts plain ETH deposits from anyone.
    /// @dev Funding the wallet needs no owner approval — only spending does.
    receive() external payable {
        emit Deposit(msg.sender, msg.value, address(this).balance);
    }

    /// @notice Proposes a transaction for the owners to confirm.
    /// @dev Submitting does not confirm: the proposer still calls
    ///      {confirmTransaction} like everyone else, which keeps the
    ///      confirmation count an honest record of explicit approvals.
    /// @param to Target address: a recipient for ETH, or a contract to call.
    /// @param value Wei to send with the call.
    /// @param data Calldata for contract calls; empty bytes for a payment.
    /// @return txIndex Index of the new transaction, used by every later step.
    function submitTransaction(address to, uint256 value, bytes calldata data)
        external
        onlyOwner
        returns (uint256 txIndex)
    {
        txIndex = transactions.length;
        transactions.push(Transaction({to: to, value: value, data: data, executed: false, numConfirmations: 0}));
        emit TransactionSubmitted(msg.sender, txIndex, to, value, data);
    }

    /// @notice Confirms a pending transaction as the calling owner.
    /// @dev Each owner confirms at most once per transaction; the
    ///      {isConfirmed} check is what guarantees the 2 confirmations the
    ///      threshold counts always come from 2 different people.
    /// @param txIndex Index of the transaction to confirm.
    function confirmTransaction(uint256 txIndex) external onlyOwner txExists(txIndex) notExecuted(txIndex) {
        if (isConfirmed[txIndex][msg.sender]) revert MultiSigWallet__TxAlreadyConfirmed(txIndex);
        isConfirmed[txIndex][msg.sender] = true;
        transactions[txIndex].numConfirmations += 1;
        emit TransactionConfirmed(msg.sender, txIndex);
    }

    /// @notice Withdraws the caller's confirmation from a pending transaction.
    /// @dev Revoking can drop a transaction back below the threshold, which
    ///      is the safety valve if an owner spots a mistake after confirming.
    /// @param txIndex Index of the transaction to un-confirm.
    function revokeConfirmation(uint256 txIndex) external onlyOwner txExists(txIndex) notExecuted(txIndex) {
        if (!isConfirmed[txIndex][msg.sender]) revert MultiSigWallet__TxNotConfirmed(txIndex);
        isConfirmed[txIndex][msg.sender] = false;
        transactions[txIndex].numConfirmations -= 1;
        emit TransactionRevoked(msg.sender, txIndex);
    }

    /// @notice Executes a transaction that has reached the threshold.
    /// @dev Any owner may trigger execution once 2 confirmations exist; the
    ///      executor does not need to be one of the confirmers. The
    ///      transaction is flagged executed BEFORE the external call
    ///      (checks-effects-interactions): if `to` is a contract that calls
    ///      back into {executeTransaction}, it finds `executed == true` and
    ///      reverts, so the payment can never be made twice. If the call
    ///      itself fails, the whole function reverts and the flag is rolled
    ///      back with it, leaving the transaction retryable.
    /// @param txIndex Index of the transaction to execute.
    function executeTransaction(uint256 txIndex) external onlyOwner txExists(txIndex) notExecuted(txIndex) {
        Transaction storage transaction = transactions[txIndex];
        if (transaction.numConfirmations < THRESHOLD) {
            revert MultiSigWallet__NotEnoughConfirmations(txIndex, transaction.numConfirmations);
        }
        transaction.executed = true;
        (bool success,) = transaction.to.call{value: transaction.value}(transaction.data);
        if (!success) revert MultiSigWallet__ExecutionFailed(txIndex);
        emit TransactionExecuted(msg.sender, txIndex);
    }

    /// @notice Returns the three owner addresses.
    /// @return The owners array, in deployment order.
    function getOwners() external view returns (address[] memory) {
        return owners;
    }

    /// @notice Returns the confirmation threshold (always 2 for this wallet).
    /// @return Number of distinct confirmations execution requires.
    function getThreshold() external pure returns (uint256) {
        return THRESHOLD;
    }

    /// @notice Returns how many transactions have ever been submitted.
    /// @return Total transaction count; valid indices are below this.
    function getTransactionCount() external view returns (uint256) {
        return transactions.length;
    }

    /// @notice Returns the full record of one transaction.
    /// @param txIndex Index of the transaction to read.
    /// @return to Target address of the transaction.
    /// @return value Wei the transaction sends.
    /// @return data Calldata the transaction carries.
    /// @return executed Whether the transaction has been executed.
    /// @return numConfirmations Current distinct confirmation count.
    function getTransaction(uint256 txIndex)
        external
        view
        txExists(txIndex)
        returns (address to, uint256 value, bytes memory data, bool executed, uint256 numConfirmations)
    {
        Transaction storage transaction = transactions[txIndex];
        return (transaction.to, transaction.value, transaction.data, transaction.executed, transaction.numConfirmations);
    }

    /// @notice Returns how many owners have confirmed a transaction.
    /// @param txIndex Index of the transaction to read.
    /// @return Current distinct confirmation count.
    function getConfirmationCount(uint256 txIndex) external view txExists(txIndex) returns (uint256) {
        return transactions[txIndex].numConfirmations;
    }
}
