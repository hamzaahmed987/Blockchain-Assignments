// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {EscrowV1} from "./EscrowV1.sol";

/// @title EscrowV2 — Escrow system, version 2 (UUPS upgrade demonstration)
/// @author Hamza Ahmed
/// @notice Version 2 proves the upgrade worked: every escrow, balance and
///         rule from V1 keeps working at the SAME proxy address, and two
///         new features appear on top:
///
///         1. Escrow titles — the buyer can attach a short human-readable
///            title to a deal ("Laptop purchase", "Logo design", ...).
///         2. Deadline extension — the buyer can give the seller more time
///            before an unaccepted escrow becomes refundable.
///
/// @dev Storage safety: V2 inherits V1 and only APPENDS new storage
///      (`escrowTitles`) after V1's variables, consuming part of V1's
///      reserved gap pattern. Nothing in V1 is reordered, renamed or
///      retyped, so the proxy's existing storage is read correctly by
///      the new code. `initializeV2` uses `reinitializer(2)` so it can
///      run exactly once, during the upgrade transaction itself.
contract EscrowV2 is EscrowV1 {
    /// @notice Human-readable title of each escrow, set by its buyer.
    /// @dev New in V2 — appended after all V1 storage.
    mapping(uint256 escrowId => string) public escrowTitles;

    event EscrowTitleSet(uint256 indexed escrowId, string title);
    event DeadlineExtended(uint256 indexed escrowId, uint256 oldDeadline, uint256 newDeadline);
    event UpgradedToV2(address indexed owner);

    error EmptyTitle();
    error NewDeadlineNotLater(uint256 currentDeadline, uint256 newDeadline);

    /// @notice One-time V2 setup, executed atomically with the upgrade
    ///         via `upgradeToAndCall`.
    function initializeV2() public reinitializer(2) {
        emit UpgradedToV2(owner());
    }

    /// @notice The implementation version — now 2.
    function version() public pure override returns (uint256) {
        return 2;
    }

    /// @notice NEW IN V2: the buyer labels their escrow with a short title.
    function setEscrowTitle(uint256 escrowId, string calldata title) external {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer) revert NotBuyer(escrowId, msg.sender);
        if (bytes(title).length == 0) revert EmptyTitle();

        escrowTitles[escrowId] = title;
        emit EscrowTitleSet(escrowId, title);
    }

    /// @notice NEW IN V2: the buyer extends the acceptance deadline,
    ///         giving the seller more time before a refund unlocks.
    /// @dev Only while the escrow is still waiting (Created or Funded),
    ///      and only forwards — a deadline can never be shortened to
    ///      trap the seller.
    function extendDeadline(uint256 escrowId, uint256 newDeadline) external {
        Escrow storage escrow = _getEscrow(escrowId);
        if (msg.sender != escrow.buyer) revert NotBuyer(escrowId, msg.sender);
        if (escrow.state != EscrowState.Created && escrow.state != EscrowState.Funded) {
            revert WrongState(escrowId, escrow.state);
        }
        if (newDeadline <= escrow.deadline) revert NewDeadlineNotLater(escrow.deadline, newDeadline);

        uint256 oldDeadline = escrow.deadline;
        escrow.deadline = newDeadline;
        emit DeadlineExtended(escrowId, oldDeadline, newDeadline);
    }

    /// @dev Reserved storage for a future V3, following the same pattern.
    uint256[49] private __gapV2;
}
