// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

/// @title EscrowV1 — Escrow system behind a UUPS upgradeable proxy (version 1)
/// @author Hamza Ahmed
/// @notice An escrow holds a buyer's money safely until a deal is done.
///
///         How it works, in plain words:
///         1. The BUYER creates an escrow naming the SELLER, an ARBITRATOR
///            (a trusted third person who settles arguments), the amount,
///            and a deadline.
///         2. The buyer DEPOSITS the exact amount into this contract. The
///            money now sits here — neither side can take it alone.
///         3. The seller ACCEPTS the escrow, agreeing to deliver the goods
///            or service.
///         4. When the buyer receives what was promised, the buyer RELEASES
///            the funds and the seller is paid.
///         5. If something goes wrong, either side can RAISE A DISPUTE.
///            The arbitrator then RESOLVES it: pay the seller, or refund
///            the buyer.
///         6. The buyer is REFUNDED if the seller refunds voluntarily, if
///            the arbitrator rules for the buyer, or if the seller never
///            accepts before the deadline.
///
/// @dev Upgradeability (UUPS pattern, OpenZeppelin):
///      - This contract is the IMPLEMENTATION. Users never call it directly;
///        they call an ERC1967 proxy that delegatecalls into this code, so
///        all state (escrows, balances) lives in the proxy.
///      - There is no constructor logic: {initialize} runs once, through
///        the proxy, right after deployment. The constructor only locks
///        the implementation itself so nobody can initialize it directly.
///      - {_authorizeUpgrade} restricts upgrades to the contract owner, so
///        only the owner can point the proxy at a new implementation
///        (see EscrowV2) while every escrow and every wei stays in place.
contract EscrowV1 is Initializable, UUPSUpgradeable, OwnableUpgradeable, ReentrancyGuardUpgradeable {
    /// @notice The stage an escrow is currently in.
    /// @dev The order matters for readability only; transitions are checked
    ///      explicitly in every function.
    enum EscrowState {
        Created, // Buyer created it, no money deposited yet.
        Funded, // Buyer deposited; waiting for the seller to accept.
        Accepted, // Seller accepted; deal is in progress.
        Disputed, // Buyer or seller raised a dispute; arbitrator decides.
        Released, // Finished: seller was paid.
        Refunded, // Finished: buyer got the money back.
        Cancelled // Finished before funding: buyer cancelled it.
    }

    /// @notice One escrow deal between a buyer and a seller.
    struct Escrow {
        address buyer; // Who pays, and who releases the funds.
        address seller; // Who delivers, and who receives the funds.
        address arbitrator; // Trusted third party who resolves disputes.
        uint256 amount; // Exact amount (wei) the buyer must deposit.
        uint256 deadline; // Unix time after which an unaccepted escrow can be refunded.
        EscrowState state; // Current stage of the deal.
    }

    /// @notice All escrows ever created, by ID (IDs start at 1).
    mapping(uint256 escrowId => Escrow) public escrows;

    /// @notice How many escrows have been created; also the latest ID.
    uint256 public escrowCount;

    // ------------------------------------------------------------------
    // Events — every state change is announced so wallets, indexers and
    // the demonstration screenshots can follow the deal step by step.
    // ------------------------------------------------------------------
    event EscrowCreated(
        uint256 indexed escrowId, address indexed buyer, address indexed seller, address arbitrator, uint256 amount, uint256 deadline
    );
    event FundsDeposited(uint256 indexed escrowId, address indexed buyer, uint256 amount);
    event EscrowAccepted(uint256 indexed escrowId, address indexed seller);
    event FundsReleased(uint256 indexed escrowId, address indexed seller, uint256 amount);
    event DisputeRaised(uint256 indexed escrowId, address indexed raisedBy);
    event DisputeResolved(uint256 indexed escrowId, address indexed arbitrator, bool releasedToSeller);
    event BuyerRefunded(uint256 indexed escrowId, address indexed buyer, uint256 amount);
    event EscrowCancelled(uint256 indexed escrowId, address indexed buyer);

    // ------------------------------------------------------------------
    // Errors — custom errors are cheaper than revert strings and say
    // exactly which rule was broken.
    // ------------------------------------------------------------------
    error ZeroAddress();
    error ZeroAmount();
    error DeadlineInPast();
    error SameParty(); // Buyer, seller and arbitrator must be three different people.
    error EscrowNotFound(uint256 escrowId);
    error WrongState(uint256 escrowId, EscrowState currentState);
    error NotBuyer(uint256 escrowId, address caller);
    error NotSeller(uint256 escrowId, address caller);
    error NotArbitrator(uint256 escrowId, address caller);
    error NotParty(uint256 escrowId, address caller);
    error IncorrectDeposit(uint256 expected, uint256 sent);
    error DeadlineNotReached(uint256 escrowId, uint256 deadline);
    error TransferFailed(address to, uint256 amount);

    /// @notice Locks the implementation contract itself.
    /// @dev `_disableInitializers()` makes it impossible to call
    ///      {initialize} on this implementation directly. Initialization
    ///      must happen through the proxy, where the state belongs.
    constructor() {
        _disableInitializers();
    }

    /// @notice Initializes the escrow system. Called once, through the proxy.
    /// @param initialOwner The account allowed to authorize UUPS upgrades.
    function initialize(address initialOwner) public initializer {
        if (initialOwner == address(0)) revert ZeroAddress();
        __Ownable_init(initialOwner);
        __UUPSUpgradeable_init();
        __ReentrancyGuard_init();
    }

    /// @notice The implementation version, so anyone can check which code
    ///         the proxy is currently running.
    function version() public pure virtual returns (uint256) {
        return 1;
    }

    // ------------------------------------------------------------------
    // 1. Create escrow
    // ------------------------------------------------------------------

    /// @notice Creates a new escrow. The caller becomes the buyer.
    /// @param seller Who will deliver and eventually be paid.
    /// @param arbitrator Trusted third party who settles a dispute.
    /// @param amount Exact amount (wei) the buyer will deposit.
    /// @param deadline Unix timestamp; if the seller has not accepted by
    ///        then, the buyer can take the deposit back.
    /// @return escrowId The ID of the new escrow (IDs start at 1).
    function createEscrow(address seller, address arbitrator, uint256 amount, uint256 deadline)
        external
        returns (uint256 escrowId)
    {
        if (seller == address(0) || arbitrator == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (deadline <= block.timestamp) revert DeadlineInPast();
        // Three separate roles keep the deal honest: the arbitrator must
        // not be one of the two sides arguing.
        if (seller == msg.sender || arbitrator == msg.sender || arbitrator == seller) revert SameParty();

        escrowId = ++escrowCount;
        escrows[escrowId] = Escrow({
            buyer: msg.sender,
            seller: seller,
            arbitrator: arbitrator,
            amount: amount,
            deadline: deadline,
            state: EscrowState.Created
        });

        emit EscrowCreated(escrowId, msg.sender, seller, arbitrator, amount, deadline);
    }

    // ------------------------------------------------------------------
    // 2. Deposit funds
    // ------------------------------------------------------------------

    /// @notice Deposits the exact escrow amount. Only the buyer, only once.
    /// @dev The deposit must match the agreed amount to the wei, so there
    ///      is never an argument about how much is being held.
    function depositFunds(uint256 escrowId) external payable nonReentrant {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer) revert NotBuyer(escrowId, msg.sender);
        if (escrow.state != EscrowState.Created) revert WrongState(escrowId, escrow.state);
        if (msg.value != escrow.amount) revert IncorrectDeposit(escrow.amount, msg.value);

        escrow.state = EscrowState.Funded;
        emit FundsDeposited(escrowId, msg.sender, msg.value);
    }

    // ------------------------------------------------------------------
    // 3. Accept escrow
    // ------------------------------------------------------------------

    /// @notice The seller accepts a funded escrow and starts the deal.
    function acceptEscrow(uint256 escrowId) external {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.seller) revert NotSeller(escrowId, msg.sender);
        if (escrow.state != EscrowState.Funded) revert WrongState(escrowId, escrow.state);

        escrow.state = EscrowState.Accepted;
        emit EscrowAccepted(escrowId, msg.sender);
    }

    // ------------------------------------------------------------------
    // 4. Release funds to the seller
    // ------------------------------------------------------------------

    /// @notice The buyer confirms delivery and releases payment to the seller.
    /// @dev State is updated before the transfer (checks-effects-interactions)
    ///      and the function is non-reentrant, so the seller can never be
    ///      paid twice.
    function releaseFunds(uint256 escrowId) external nonReentrant {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer) revert NotBuyer(escrowId, msg.sender);
        if (escrow.state != EscrowState.Accepted) revert WrongState(escrowId, escrow.state);

        escrow.state = EscrowState.Released;
        _pay(escrow.seller, escrow.amount);
        emit FundsReleased(escrowId, escrow.seller, escrow.amount);
    }

    // ------------------------------------------------------------------
    // 5. Raise a dispute
    // ------------------------------------------------------------------

    /// @notice Either the buyer or the seller freezes the escrow for the
    ///         arbitrator. While disputed, nobody can release or refund.
    function raiseDispute(uint256 escrowId) external {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer && msg.sender != escrow.seller) revert NotParty(escrowId, msg.sender);
        if (escrow.state != EscrowState.Funded && escrow.state != EscrowState.Accepted) {
            revert WrongState(escrowId, escrow.state);
        }

        escrow.state = EscrowState.Disputed;
        emit DisputeRaised(escrowId, msg.sender);
    }

    // ------------------------------------------------------------------
    // 6. Resolve a dispute
    // ------------------------------------------------------------------

    /// @notice The arbitrator settles a disputed escrow.
    /// @param releaseToSeller True pays the seller; false refunds the buyer.
    function resolveDispute(uint256 escrowId, bool releaseToSeller) external nonReentrant {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.arbitrator) revert NotArbitrator(escrowId, msg.sender);
        if (escrow.state != EscrowState.Disputed) revert WrongState(escrowId, escrow.state);

        emit DisputeResolved(escrowId, msg.sender, releaseToSeller);
        if (releaseToSeller) {
            escrow.state = EscrowState.Released;
            _pay(escrow.seller, escrow.amount);
            emit FundsReleased(escrowId, escrow.seller, escrow.amount);
        } else {
            escrow.state = EscrowState.Refunded;
            _pay(escrow.buyer, escrow.amount);
            emit BuyerRefunded(escrowId, escrow.buyer, escrow.amount);
        }
    }

    // ------------------------------------------------------------------
    // 7. Refund the buyer
    // ------------------------------------------------------------------

    /// @notice Returns the deposit to the buyer without a dispute.
    /// @dev Two honest paths lead here:
    ///      - the SELLER refunds voluntarily (funded or accepted escrow), or
    ///      - the BUYER reclaims the deposit when the seller never accepted
    ///        before the deadline.
    ///      A disputed escrow cannot be refunded this way — that decision
    ///      belongs to the arbitrator.
    function refundBuyer(uint256 escrowId) external nonReentrant {
        Escrow storage escrow = _getEscrow(escrowId);
        if (escrow.state != EscrowState.Funded && escrow.state != EscrowState.Accepted) {
            revert WrongState(escrowId, escrow.state);
        }

        bool sellerRefunds = msg.sender == escrow.seller;
        bool buyerReclaimsAfterDeadline =
            msg.sender == escrow.buyer && escrow.state == EscrowState.Funded && block.timestamp > escrow.deadline;

        if (!sellerRefunds && !buyerReclaimsAfterDeadline) {
            if (msg.sender == escrow.buyer && escrow.state == EscrowState.Funded) {
                revert DeadlineNotReached(escrowId, escrow.deadline);
            }
            revert NotParty(escrowId, msg.sender);
        }

        escrow.state = EscrowState.Refunded;
        _pay(escrow.buyer, escrow.amount);
        emit BuyerRefunded(escrowId, escrow.buyer, escrow.amount);
    }

    /// @notice The buyer cancels an escrow that was never funded.
    function cancelEscrow(uint256 escrowId) external {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer) revert NotBuyer(escrowId, msg.sender);
        if (escrow.state != EscrowState.Created) revert WrongState(escrowId, escrow.state);

        escrow.state = EscrowState.Cancelled;
        emit EscrowCancelled(escrowId, msg.sender);
    }

    // ------------------------------------------------------------------
    // Views
    // ------------------------------------------------------------------

    /// @notice Reads one escrow in full.
    function getEscrow(uint256 escrowId) external view returns (Escrow memory) {
        return _getEscrow(escrowId);
    }

    // ------------------------------------------------------------------
    // Internal helpers
    // ------------------------------------------------------------------

    /// @dev Loads an escrow or reverts if the ID does not exist.
    ///      Internal (not private) so EscrowV2 can reuse it.
    function _getEscrow(uint256 escrowId) internal view returns (Escrow storage escrow) {
        if (escrowId == 0 || escrowId > escrowCount) revert EscrowNotFound(escrowId);
        escrow = escrows[escrowId];
    }

    /// @dev Sends ETH with a low-level call (works for wallets and contracts)
    ///      and reverts the whole transaction if the payment fails, so an
    ///      escrow can never be marked paid when no money moved.
    function _pay(address to, uint256 amount) internal {
        (bool success,) = payable(to).call{value: amount}("");
        if (!success) revert TransferFailed(to, amount);
    }

    /// @notice Only the owner may upgrade the proxy to a new implementation.
    /// @dev This single function is the heart of UUPS security: the upgrade
    ///      logic lives in the implementation, so authorizing it here is
    ///      what stops anyone else from replacing the escrow rules.
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    /// @dev Reserved storage space so future versions can add variables
    ///      without shifting the layout of anything already stored.
    uint256[48] private __gap;
}
