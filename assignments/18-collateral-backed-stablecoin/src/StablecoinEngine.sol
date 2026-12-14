// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {DscToken} from "./DscToken.sol";
import {CollateralToken} from "./CollateralToken.sol";
import {MockPriceFeed} from "./MockPriceFeed.sol";

/// @title StablecoinEngine
/// @notice The core of Assignment 18: a collateral-backed stablecoin system
///         modelled on Patrick Collins' Decentralized Stable Coin (DSC)
///         project. Users lock collateral (a WETH stand-in), mint DSC worth
///         at most half the collateral's dollar value, repay DSC to unlock
///         collateral, and get liquidated if the collateral price falls so
///         far that their position is no longer safely backed.
/// @dev Design in one paragraph: DSC targets $1. It is never minted for free;
///      every DSC is someone's debt, recorded in `s_dscMinted`, and that debt
///      must stay overcollateralized. The liquidation threshold is 50, which
///      means only 50% of the collateral value counts towards backing debt,
///      so a position must hold at least $2 of collateral per $1 of DSC
///      (200% overcollateralized). The health factor measures safety:
///
///          healthFactor = (collateralValueInUsd * 50 / 100) / debt
///
///      A health factor of 1e18 (written as 1.0) is the minimum. Below it,
///      anyone may liquidate: repay part of the debt and receive the
///      matching collateral plus a 10% bonus, which is the incentive that
///      keeps the system solvent without any central operator.
///
///      Precision: the price feed answers with 8 decimals while token
///      amounts use 18. Multiplying the feed answer by 1e10 lifts it to 18
///      decimals, after which all dollar values are 18-decimal numbers and
///      1 DSC (1e18 units) equals exactly $1 (1e18) of debt.
contract StablecoinEngine {
    /// @notice Emitted when a user locks collateral in the engine.
    event CollateralDeposited(address indexed user, uint256 amount);

    /// @notice Emitted when collateral leaves the engine back to a user.
    /// @dev During liquidation `redeemedFrom` is the liquidated borrower and
    ///      `redeemedTo` is the liquidator who receives the collateral.
    event CollateralRedeemed(address indexed redeemedFrom, address indexed redeemedTo, uint256 amount);

    /// @notice Emitted when a user mints new DSC (takes on debt).
    event DscMinted(address indexed user, uint256 amount);

    /// @notice Emitted when DSC debt is repaid and the DSC is burned.
    /// @dev During liquidation `onBehalfOf` is the borrower whose debt shrinks
    ///      and `dscFrom` is the liquidator who supplied the DSC.
    event DscBurned(address indexed onBehalfOf, address indexed dscFrom, uint256 amount);

    /// @notice Emitted when an unhealthy position is liquidated.
    event Liquidated(address indexed user, address indexed liquidator, uint256 debtCovered, uint256 collateralSeized);

    /// @notice An amount of zero was passed where a positive amount is needed.
    error StablecoinEngine__NeedsMoreThanZero();

    /// @notice A token transfer returned false.
    error StablecoinEngine__TransferFailed();

    /// @notice The action would push the health factor below the minimum.
    /// @param healthFactor The health factor the position would end up with.
    error StablecoinEngine__BreaksHealthFactor(uint256 healthFactor);

    /// @notice Liquidation was attempted on a position that is still healthy.
    error StablecoinEngine__HealthFactorOk();

    /// @notice The liquidation did not improve the borrower's health factor.
    error StablecoinEngine__HealthFactorNotImproved();

    /// @notice The debt to cover is larger than the borrower's whole debt.
    error StablecoinEngine__DebtToCoverTooLarge();

    /// @notice The collateral to seize is larger than the borrower deposited.
    error StablecoinEngine__NotEnoughCollateral();

    /// @notice A re-entrant call was attempted while the engine was busy.
    error StablecoinEngine__ReentrantCall();

    /// @notice The price feed reported a zero or negative price.
    error StablecoinEngine__InvalidPrice();

    /// @notice 18-decimal fixed-point precision used for all dollar values.
    uint256 private constant PRECISION = 1e18;

    /// @notice Lifts the feed's 8-decimal answer to 18 decimals (1e18 / 1e8).
    uint256 private constant ADDITIONAL_FEED_PRECISION = 1e10;

    /// @notice Only this percentage of collateral value counts as backing.
    /// @dev 50 means $2 of collateral must back every $1 of DSC at minimum.
    uint256 public constant LIQUIDATION_THRESHOLD = 50;

    /// @notice Denominator for the percentage constants above.
    uint256 public constant LIQUIDATION_PRECISION = 100;

    /// @notice Extra collateral a liquidator earns, as a percentage.
    /// @dev 10 means covering $1,000 of debt pays out $1,100 of collateral.
    uint256 public constant LIQUIDATION_BONUS = 10;

    /// @notice Minimum health factor, 1.0 in 18-decimal fixed point.
    uint256 public constant MIN_HEALTH_FACTOR = 1e18;

    /// @notice The DSC token this engine mints and burns.
    DscToken private immutable i_dsc;

    /// @notice The collateral token users deposit (WETH stand-in).
    CollateralToken private immutable i_collateralToken;

    /// @notice The ETH/USD price feed used to value collateral.
    MockPriceFeed private immutable i_priceFeed;

    /// @notice Collateral each user has locked in the engine.
    mapping(address user => uint256 amount) private s_collateralDeposited;

    /// @notice DSC debt each user owes the system.
    mapping(address user => uint256 amount) private s_dscMinted;

    /// @dev Simple reentrancy lock: 1 = free, 2 = inside a guarded function.
    uint256 private s_reentrancyStatus = 1;

    /// @notice Deploys the engine wired to its token, collateral and feed.
    /// @dev After deployment the DSC token's ownership must be transferred to
    ///      this engine, otherwise minting and burning will revert.
    /// @param dsc Address of the {DscToken} contract.
    /// @param collateralToken Address of the {CollateralToken} contract.
    /// @param priceFeed Address of the ETH/USD price feed.
    constructor(address dsc, address collateralToken, address priceFeed) {
        i_dsc = DscToken(dsc);
        i_collateralToken = CollateralToken(collateralToken);
        i_priceFeed = MockPriceFeed(priceFeed);
    }

    /// @notice Rejects zero amounts, which can only be caller mistakes.
    modifier moreThanZero(uint256 amount) {
        if (amount == 0) revert StablecoinEngine__NeedsMoreThanZero();
        _;
    }

    /// @notice Blocks re-entrant calls while tokens are moving.
    /// @dev The engine follows checks-effects-interactions everywhere, and
    ///      this guard is a second line of defence around external calls.
    modifier nonReentrant() {
        if (s_reentrancyStatus == 2) revert StablecoinEngine__ReentrantCall();
        s_reentrancyStatus = 2;
        _;
        s_reentrancyStatus = 1;
    }

    /*//////////////////////////////////////////////////////////////
                        DEPOSIT AND MINT
    //////////////////////////////////////////////////////////////*/

    /// @notice Locks collateral in the engine. Approve the engine first.
    /// @param amountCollateral Collateral to deposit, 18-decimal units.
    function depositCollateral(uint256 amountCollateral) external moreThanZero(amountCollateral) nonReentrant {
        _depositCollateral(msg.sender, amountCollateral);
    }

    /// @notice Mints DSC against collateral already deposited.
    /// @dev Reverts if the new debt would push the health factor below 1.0,
    ///      which is exactly the rule "debt may not exceed half the
    ///      collateral's dollar value".
    /// @param amountDscToMint DSC to mint, 18-decimal units ($1 each).
    function mintDsc(uint256 amountDscToMint) external moreThanZero(amountDscToMint) nonReentrant {
        _mintDsc(msg.sender, amountDscToMint);
    }

    /// @notice Deposits collateral and mints DSC in a single transaction.
    /// @param amountCollateral Collateral to deposit, 18-decimal units.
    /// @param amountDscToMint DSC to mint against it, 18-decimal units.
    function depositAndMint(uint256 amountCollateral, uint256 amountDscToMint)
        external
        moreThanZero(amountCollateral)
        moreThanZero(amountDscToMint)
        nonReentrant
    {
        _depositCollateral(msg.sender, amountCollateral);
        _mintDsc(msg.sender, amountDscToMint);
    }

    /*//////////////////////////////////////////////////////////////
                        BURN AND REDEEM
    //////////////////////////////////////////////////////////////*/

    /// @notice Repays DSC debt. Approve the engine to pull the DSC first.
    /// @dev Burning DSC shrinks the debt, which raises the health factor and
    ///      eventually lets the user withdraw all of their collateral.
    /// @param amountDsc DSC to burn, 18-decimal units.
    function burnDsc(uint256 amountDsc) external moreThanZero(amountDsc) nonReentrant {
        _burnDsc(msg.sender, msg.sender, amountDsc);
        // Burning can only improve the health factor, but the check is kept
        // for symmetry with the reference design and costs almost nothing.
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    /// @notice Withdraws collateral back to the caller.
    /// @dev Reverts if the remaining collateral would leave the position
    ///      undercollateralized (health factor below 1.0).
    /// @param amountCollateral Collateral to withdraw, 18-decimal units.
    function redeemCollateral(uint256 amountCollateral) external moreThanZero(amountCollateral) nonReentrant {
        _redeemCollateral(msg.sender, msg.sender, amountCollateral);
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    /// @notice Repays DSC and withdraws collateral in one transaction: the
    ///         clean way to close a position completely.
    /// @param amountDsc DSC debt to repay, 18-decimal units.
    /// @param amountCollateral Collateral to withdraw, 18-decimal units.
    function redeemForDsc(uint256 amountDsc, uint256 amountCollateral)
        external
        moreThanZero(amountDsc)
        moreThanZero(amountCollateral)
        nonReentrant
    {
        _burnDsc(msg.sender, msg.sender, amountDsc);
        _redeemCollateral(msg.sender, msg.sender, amountCollateral);
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    /*//////////////////////////////////////////////////////////////
                            LIQUIDATION
    //////////////////////////////////////////////////////////////*/

    /// @notice Liquidates an unhealthy position: the caller repays part of
    ///         the borrower's debt and receives that value in collateral
    ///         plus a 10% bonus.
    /// @dev Worked example from the tests: a borrower deposited 10 collateral
    ///      at $2,000 and minted 5,000 DSC (health factor 2.0). The price
    ///      falls to $900, so the collateral is worth $9,000, only $4,500 of
    ///      it counts as backing, and the health factor is 4500/5000 = 0.9.
    ///      A liquidator covering 2,000 DSC receives collateral worth $2,000
    ///      at the $900 price (2.222... tokens) plus a 10% bonus
    ///      (0.222... tokens), 2.444... tokens in total. The borrower is left
    ///      with 7.555... tokens ($6,800) against 3,000 DSC of debt, a health
    ///      factor of 3400/3000 = 1.133..., safely above 1 again.
    /// @param user The unhealthy borrower to liquidate.
    /// @param debtToCover DSC debt the caller repays on the borrower's behalf.
    function liquidate(address user, uint256 debtToCover) external moreThanZero(debtToCover) nonReentrant {
        uint256 startingHealthFactor = _healthFactor(user);
        if (startingHealthFactor >= MIN_HEALTH_FACTOR) {
            revert StablecoinEngine__HealthFactorOk();
        }
        if (debtToCover > s_dscMinted[user]) revert StablecoinEngine__DebtToCoverTooLarge();

        // Collateral worth exactly `debtToCover` dollars at the current
        // price, plus the 10% liquidation bonus on top.
        uint256 tokenAmountFromDebtCovered = getTokenAmountFromUsd(debtToCover);
        uint256 bonusCollateral = (tokenAmountFromDebtCovered * LIQUIDATION_BONUS) / LIQUIDATION_PRECISION;
        uint256 totalCollateralToRedeem = tokenAmountFromDebtCovered + bonusCollateral;
        if (totalCollateralToRedeem > s_collateralDeposited[user]) {
            revert StablecoinEngine__NotEnoughCollateral();
        }

        // Effects first, then the token movements: seize the collateral to
        // the liquidator and burn the DSC the liquidator supplied.
        _redeemCollateral(user, msg.sender, totalCollateralToRedeem);
        _burnDsc(user, msg.sender, debtToCover);

        // A liquidation must actually help. If the price crashed so far that
        // even the bonus-adjusted seizure leaves the position worse off, the
        // whole liquidation is rolled back instead of harming the borrower.
        uint256 endingHealthFactor = _healthFactor(user);
        if (endingHealthFactor <= startingHealthFactor) {
            revert StablecoinEngine__HealthFactorNotImproved();
        }
        // The liquidator's own position must stay healthy too.
        _revertIfHealthFactorIsBroken(msg.sender);

        emit Liquidated(user, msg.sender, debtToCover, totalCollateralToRedeem);
    }

    /*//////////////////////////////////////////////////////////////
                        PRICE CONVERSIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Converts a collateral amount to its dollar value.
    /// @dev Example: 10 tokens at $2,000. The feed answers 2000e8; lifting it
    ///      by 1e10 gives 2000e18, and (2000e18 * 10e18) / 1e18 = 20000e18,
    ///      i.e. $20,000 in 18-decimal fixed point.
    /// @param tokenAmount Collateral amount, 18-decimal units.
    /// @return Dollar value, 18-decimal units (1e18 = $1).
    function getUsdValue(uint256 tokenAmount) public view returns (uint256) {
        uint256 price = _getPrice18Decimals();
        return (price * tokenAmount) / PRECISION;
    }

    /// @notice Converts a dollar amount to the collateral amount worth that
    ///         many dollars at the current price. The inverse of {getUsdValue}.
    /// @dev Example: $5,000 at $2,000 per token is 5000e18 * 1e18 / 2000e18
    ///      = 2.5e18, i.e. 2.5 tokens. Liquidations use this to work out how
    ///      much collateral a repaid debt buys.
    /// @param usdAmountInWei Dollar amount, 18-decimal units (1e18 = $1).
    /// @return Collateral amount, 18-decimal units.
    function getTokenAmountFromUsd(uint256 usdAmountInWei) public view returns (uint256) {
        uint256 price = _getPrice18Decimals();
        return (usdAmountInWei * PRECISION) / price;
    }

    /// @notice Dollar value of all collateral a user has deposited.
    /// @param user Account to value.
    /// @return Dollar value, 18-decimal units (1e18 = $1).
    function getAccountCollateralValue(address user) public view returns (uint256) {
        return getUsdValue(s_collateralDeposited[user]);
    }

    /// @notice A user's health factor: how safely their debt is backed.
    /// @dev healthFactor = (collateralValue * 50 / 100) / debt, scaled by
    ///      1e18. 2e18 means the position could survive the collateral price
    ///      halving; 1e18 is the liquidation boundary; below 1e18 the
    ///      position can be liquidated. A user with no debt has infinite
    ///      health, represented by the largest possible uint256.
    /// @param user Account to check.
    /// @return Health factor in 18-decimal fixed point (1e18 = 1.0).
    function getHealthFactor(address user) external view returns (uint256) {
        return _healthFactor(user);
    }

    /// @notice A user's full position: debt and collateral value.
    /// @param user Account to read.
    /// @return totalDscMinted DSC debt the user owes.
    /// @return collateralValueInUsd Dollar value of their collateral.
    function getAccountInformation(address user)
        external
        view
        returns (uint256 totalDscMinted, uint256 collateralValueInUsd)
    {
        return (s_dscMinted[user], getAccountCollateralValue(user));
    }

    /// @notice Collateral a user has locked in the engine.
    /// @param user Account to read.
    /// @return Collateral amount, 18-decimal units.
    function getCollateralBalanceOf(address user) external view returns (uint256) {
        return s_collateralDeposited[user];
    }

    /// @notice DSC debt a user owes.
    /// @param user Account to read.
    /// @return Debt amount, 18-decimal units.
    function getDscMintedOf(address user) external view returns (uint256) {
        return s_dscMinted[user];
    }

    /// @notice Address of the DSC token.
    /// @return The DSC token contract.
    function getDsc() external view returns (address) {
        return address(i_dsc);
    }

    /// @notice Address of the collateral token.
    /// @return The collateral token contract.
    function getCollateralToken() external view returns (address) {
        return address(i_collateralToken);
    }

    /// @notice Address of the price feed.
    /// @return The price feed contract.
    function getPriceFeed() external view returns (address) {
        return address(i_priceFeed);
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL LOGIC
    //////////////////////////////////////////////////////////////*/

    /// @dev Records the deposit, then pulls the collateral from the user.
    function _depositCollateral(address user, uint256 amountCollateral) internal {
        s_collateralDeposited[user] += amountCollateral;
        emit CollateralDeposited(user, amountCollateral);
        bool success = i_collateralToken.transferFrom(user, address(this), amountCollateral);
        if (!success) revert StablecoinEngine__TransferFailed();
    }

    /// @dev Records the debt, checks the health factor, then mints. Checking
    ///      before minting means an over-limit mint never creates DSC.
    function _mintDsc(address user, uint256 amountDscToMint) internal {
        s_dscMinted[user] += amountDscToMint;
        _revertIfHealthFactorIsBroken(user);
        bool minted = i_dsc.mint(user, amountDscToMint);
        if (!minted) revert StablecoinEngine__TransferFailed();
        emit DscMinted(user, amountDscToMint);
    }

    /// @dev Reduces `onBehalfOf`'s debt using DSC pulled from `dscFrom`.
    ///      For a normal repayment both are the same person; in a liquidation
    ///      the liquidator pays and the borrower's debt shrinks.
    function _burnDsc(address onBehalfOf, address dscFrom, uint256 amountDsc) internal {
        s_dscMinted[onBehalfOf] -= amountDsc;
        bool success = i_dsc.transferFrom(dscFrom, address(this), amountDsc);
        if (!success) revert StablecoinEngine__TransferFailed();
        i_dsc.burn(amountDsc);
        emit DscBurned(onBehalfOf, dscFrom, amountDsc);
    }

    /// @dev Reduces `from`'s recorded collateral and sends it to `to`. In a
    ///      liquidation the collateral moves from borrower to liquidator.
    function _redeemCollateral(address from, address to, uint256 amountCollateral) internal {
        if (s_collateralDeposited[from] < amountCollateral) {
            revert StablecoinEngine__NotEnoughCollateral();
        }
        s_collateralDeposited[from] -= amountCollateral;
        emit CollateralRedeemed(from, to, amountCollateral);
        bool success = i_collateralToken.transfer(to, amountCollateral);
        if (!success) revert StablecoinEngine__TransferFailed();
    }

    /// @dev The health factor formula described in the contract notice.
    function _healthFactor(address user) internal view returns (uint256) {
        uint256 totalDscMinted = s_dscMinted[user];
        if (totalDscMinted == 0) return type(uint256).max;
        uint256 collateralValueInUsd = getAccountCollateralValue(user);
        // Only LIQUIDATION_THRESHOLD percent of the value counts as backing.
        uint256 collateralAdjustedForThreshold = (collateralValueInUsd * LIQUIDATION_THRESHOLD) / LIQUIDATION_PRECISION;
        return (collateralAdjustedForThreshold * PRECISION) / totalDscMinted;
    }

    /// @dev Reverts with the would-be health factor when it is below 1.0.
    function _revertIfHealthFactorIsBroken(address user) internal view {
        uint256 userHealthFactor = _healthFactor(user);
        if (userHealthFactor < MIN_HEALTH_FACTOR) {
            revert StablecoinEngine__BreaksHealthFactor(userHealthFactor);
        }
    }

    /// @dev Reads the feed and lifts its 8-decimal answer to 18 decimals.
    function _getPrice18Decimals() internal view returns (uint256) {
        (, int256 answer,,,) = i_priceFeed.latestRoundData();
        if (answer <= 0) revert StablecoinEngine__InvalidPrice();
        return uint256(answer) * ADDITIONAL_FEED_PRECISION;
    }
}
