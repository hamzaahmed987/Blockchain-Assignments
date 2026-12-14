// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {FeeEngineV1} from "./FeeEngineV1.sol";

/// @title FeeEngineV2
/// @notice Version 2 of the Assignment 19 engine: identical to V1 except
///         that every successful mint now charges a flat $1 fee. The
///         borrower's debt grows by `amount + 1e18`, the borrower receives
///         `amount`, and the treasury receives exactly 1e18 (one whole
///         stablecoin, worth $1).
/// @dev How the upgrade stays safe:
///      1. V2 inherits V1, so the storage layout is byte-for-byte the same.
///         Every collateral balance and debt written under V1 is read back
///         correctly under V2; nothing is migrated or copied.
///      2. Only the internal {_mintStablecoin} hook is overridden, plus the
///         `initializeV2` reinitializer. Deposits, burns, redemptions and
///         the health-factor maths are inherited unchanged.
///      3. `initializeV2` runs inside the same transaction as the upgrade
///         (passed as `data` to `upgradeToAndCall`), so the fee never
///         exists without a treasury to receive it.
///      4. The fee is real debt: it counts in the health factor, so a mint
///         that would only just fit without the fee correctly reverts with
///         it. The borrower eventually repays amount + fee to fully close.
contract FeeEngineV2 is FeeEngineV1 {
    /// @notice Emitted on every mint, recording the flat fee taken.
    event MintFeeCharged(address indexed user, address indexed treasury, uint256 fee);

    /// @notice The flat minting fee: exactly one stablecoin, worth $1.
    uint256 public constant MINT_FEE = 1e18;

    /// @notice Reinitializer run once, atomically with the upgrade, to switch
    ///         on the fee and name the treasury that receives it.
    /// @dev Guarded by the stored version: it only runs when the version is
    ///      exactly 1 (V1 initialized, V2 not yet), and it bumps the version
    ///      to 2, so a second call always reverts. It also cannot run on a
    ///      fresh proxy that never went through V1's `initialize`.
    /// @param treasuryAddress Account that will receive the $1 minting fees.
    function initializeV2(address treasuryAddress) external {
        if (s_initializedVersion != 1) revert FeeEngine__AlreadyInitialized();
        if (treasuryAddress == address(0)) revert FeeEngine__ZeroAddress();
        s_initializedVersion = 2;
        treasury = treasuryAddress;
        emit Initialized(owner, 2);
    }

    /// @notice The minting hook with the flat $1 fee.
    /// @dev Worked example from the tests: a borrower who already owes 5,000
    ///      against $20,000 of collateral mints 100 more. Debt becomes
    ///      5,000 + 100 + 1 = 5,101; the borrower receives 100; the treasury
    ///      receives exactly 1e18. The health factor becomes
    ///      (20000 * 50%) / 5101 = 10000/5101 = 1.9604..., slightly lower
    ///      than the 10000/5100 = 1.9607... it would be without the fee,
    ///      because the fee is genuine extra debt.
    /// @param user Borrower taking on the debt.
    /// @param amount Stablecoins the borrower receives (fee excluded).
    function _mintStablecoin(address user, uint256 amount) internal override {
        // Debt grows by the amount received plus the flat fee, and the
        // health factor is checked against that full figure before any
        // token is minted.
        s_debt[user] += amount + MINT_FEE;
        _revertIfHealthFactorIsBroken(user);

        bool mintedToUser = stablecoin.mint(user, amount);
        if (!mintedToUser) revert FeeEngine__TransferFailed();
        bool mintedToTreasury = stablecoin.mint(treasury, MINT_FEE);
        if (!mintedToTreasury) revert FeeEngine__TransferFailed();

        emit StablecoinMinted(user, amount);
        emit MintFeeCharged(user, treasury, MINT_FEE);
    }
}
