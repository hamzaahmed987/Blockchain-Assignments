// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {FeeStablecoin} from "./FeeStablecoin.sol";
import {FeeCollateralToken} from "./FeeCollateralToken.sol";
import {FeeMockPriceFeed} from "./FeeMockPriceFeed.sol";

/// @title FeeEngineV1
/// @notice Version 1 of the Assignment 19 stablecoin engine: a
///         collateral-backed stablecoin (50% liquidation threshold, so $2 of
///         collateral backs every $1 of debt) with fee-free minting, built to
///         live behind a UUPS proxy so it can later be upgraded to
///         {FeeEngineV2}, which adds a flat $1 minting fee.
/// @dev UUPS in brief: users always talk to the proxy address. The proxy
///      holds all state (collateral balances, debts, owner) and delegatecalls
///      into this implementation for logic. `upgradeToAndCall` lives here, in
///      the implementation, and simply rewrites the ERC-1967 implementation
///      slot inside the proxy. Because state never moves, every borrower
///      position survives the upgrade untouched, and because the stablecoin
///      token's owner is the proxy address, minting rights survive too.
///
///      Storage layout warning: the variables below are the contract's
///      permanent layout. V2 inherits this contract and appends nothing that
///      shifts them, which is what keeps existing positions readable after
///      the upgrade. The `treasury` slot already exists in V1 (unused, zero)
///      so V2 can start using it without moving anything.
contract FeeEngineV1 {
    /// @notice Emitted when a user locks collateral in the engine.
    event CollateralDeposited(address indexed user, uint256 amount);

    /// @notice Emitted when collateral is withdrawn back to a user.
    event CollateralRedeemed(address indexed user, uint256 amount);

    /// @notice Emitted when a user mints stablecoins (takes on debt).
    /// @dev `amount` is what the borrower receives. In V2 the debt grows by
    ///      `amount + 1e18` because of the fee; see {FeeEngineV2}.
    event StablecoinMinted(address indexed user, uint256 amount);

    /// @notice Emitted when stablecoin debt is repaid and burned.
    event StablecoinBurned(address indexed user, uint256 amount);

    /// @notice Emitted when the proxy is upgraded to a new implementation.
    event Upgraded(address indexed newImplementation);

    /// @notice Emitted once, when the engine is initialized behind the proxy.
    event Initialized(address indexed owner, uint256 version);

    /// @notice An amount of zero was passed where a positive amount is needed.
    error FeeEngine__NeedsMoreThanZero();

    /// @notice A token transfer returned false.
    error FeeEngine__TransferFailed();

    /// @notice The action would push the health factor below the minimum.
    /// @param healthFactor The health factor the position would end up with.
    error FeeEngine__BreaksHealthFactor(uint256 healthFactor);

    /// @notice The caller is not the engine owner.
    error FeeEngine__NotOwner();

    /// @notice Initialization was attempted more than once, or a
    ///         reinitializer was run out of order.
    error FeeEngine__AlreadyInitialized();

    /// @notice A zero address was passed where a real address is required.
    error FeeEngine__ZeroAddress();

    /// @notice The price feed reported a zero or negative price.
    error FeeEngine__InvalidPrice();

    /// @notice A UUPS function was called on the implementation directly
    ///         instead of through the proxy.
    error FeeEngine__NotThroughProxy();

    /// @notice The proposed new implementation is not UUPS-compatible.
    error FeeEngine__InvalidImplementation();

    /// @notice A re-entrant call was attempted while the engine was busy.
    error FeeEngine__ReentrantCall();

    /// @notice ERC-1967 slot where the proxy stores the implementation
    ///         address: keccak256("eip1967.proxy.implementation") - 1.
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    /// @notice 18-decimal fixed-point precision for all dollar values.
    uint256 internal constant PRECISION = 1e18;

    /// @notice Lifts the feed's 8-decimal answer to 18 decimals.
    uint256 internal constant ADDITIONAL_FEED_PRECISION = 1e10;

    /// @notice Only this percentage of collateral value counts as backing.
    uint256 public constant LIQUIDATION_THRESHOLD = 50;

    /// @notice Denominator for the percentage constant above.
    uint256 public constant LIQUIDATION_PRECISION = 100;

    /// @notice Minimum health factor, 1.0 in 18-decimal fixed point.
    uint256 public constant MIN_HEALTH_FACTOR = 1e18;

    /*//////////////////////////////////////////////////////////////
                        STORAGE (DO NOT REORDER)
    //////////////////////////////////////////////////////////////*/

    /// @notice Engine owner: the only account allowed to upgrade.
    address public owner;

    /// @notice The stablecoin this engine mints and burns.
    FeeStablecoin public stablecoin;

    /// @notice The collateral token borrowers deposit.
    FeeCollateralToken public collateralToken;

    /// @notice The ETH/USD price feed used to value collateral.
    FeeMockPriceFeed public priceFeed;

    /// @notice Account that receives minting fees. Unused (zero) in V1;
    ///         set by V2's `initializeV2` during the upgrade.
    address public treasury;

    /// @notice Initialization version: 0 before `initialize`, 1 after it,
    ///         2 after V2's `initializeV2`. Guards every initializer.
    uint256 internal s_initializedVersion;

    /// @notice Collateral each user has locked in the engine.
    mapping(address user => uint256 amount) internal s_collateralDeposited;

    /// @notice Stablecoin debt each user owes, fees included in V2.
    mapping(address user => uint256 amount) internal s_debt;

    /// @dev Simple reentrancy lock: 1 = free, 2 = inside a guarded function.
    uint256 internal s_reentrancyStatus;

    /// @notice This implementation's own address, baked in at deployment.
    /// @dev Comparing `address(this)` against it tells whether a call arrived
    ///      through the proxy (delegatecall: `address(this)` is the proxy) or
    ///      hit the implementation directly. Immutables live in bytecode, not
    ///      storage, so they never disturb the layout above.
    address private immutable i_self;

    /// @notice Locks the implementation itself against initialization.
    /// @dev The bare implementation must never be usable on its own: setting
    ///      the version to the maximum makes `initialize` revert here, while
    ///      the proxy's fresh storage still starts at version 0.
    constructor() {
        i_self = address(this);
        s_initializedVersion = type(uint256).max;
        s_reentrancyStatus = 1;
    }

    /// @notice Restricts a function to the engine owner.
    modifier onlyOwner() {
        if (msg.sender != owner) revert FeeEngine__NotOwner();
        _;
    }

    /// @notice Ensures the call arrived through the proxy via delegatecall.
    modifier onlyProxy() {
        if (address(this) == i_self) revert FeeEngine__NotThroughProxy();
        _;
    }

    /// @notice Rejects zero amounts.
    modifier moreThanZero(uint256 amount) {
        if (amount == 0) revert FeeEngine__NeedsMoreThanZero();
        _;
    }

    /// @notice Blocks re-entrant calls while tokens are moving.
    modifier nonReentrant() {
        if (s_reentrancyStatus == 2) revert FeeEngine__ReentrantCall();
        s_reentrancyStatus = 2;
        _;
        s_reentrancyStatus = 1;
    }

    /*//////////////////////////////////////////////////////////////
                        INITIALIZATION
    //////////////////////////////////////////////////////////////*/

    /// @notice Initializes the engine behind the proxy. Runs exactly once,
    ///         as part of the proxy deployment.
    /// @dev This replaces the constructor, because a constructor would write
    ///      to the implementation's storage instead of the proxy's. The
    ///      caller (the deployer, preserved through the proxy constructor's
    ///      delegatecall) becomes the owner.
    /// @param stablecoinAddress The {FeeStablecoin} token.
    /// @param collateralTokenAddress The {FeeCollateralToken} token.
    /// @param priceFeedAddress The ETH/USD price feed.
    function initialize(address stablecoinAddress, address collateralTokenAddress, address priceFeedAddress)
        external
        virtual
    {
        if (s_initializedVersion != 0) revert FeeEngine__AlreadyInitialized();
        if (stablecoinAddress == address(0) || collateralTokenAddress == address(0) || priceFeedAddress == address(0)) {
            revert FeeEngine__ZeroAddress();
        }
        s_initializedVersion = 1;
        s_reentrancyStatus = 1;
        owner = msg.sender;
        stablecoin = FeeStablecoin(stablecoinAddress);
        collateralToken = FeeCollateralToken(collateralTokenAddress);
        priceFeed = FeeMockPriceFeed(priceFeedAddress);
        emit Initialized(msg.sender, 1);
    }

    /// @notice Current engine version: 1 under V1, 2 after the V2 upgrade.
    /// @return The initialization version stored in the proxy.
    function version() external view virtual returns (uint256) {
        return s_initializedVersion;
    }

    /*//////////////////////////////////////////////////////////////
                        UUPS UPGRADE
    //////////////////////////////////////////////////////////////*/

    /// @notice ERC-1822 identifier proving this contract is UUPS-upgradeable.
    /// @dev `upgradeToAndCall` asks the candidate implementation for this
    ///      value and refuses the upgrade unless it returns the ERC-1967
    ///      implementation slot, which prevents upgrading to a contract that
    ///      could never be upgraded again.
    /// @return The ERC-1967 implementation slot.
    function proxiableUUID() external view virtual returns (bytes32) {
        if (address(this) == i_self) {
            // Called on the implementation directly: the correct answer.
            return IMPLEMENTATION_SLOT;
        }
        // Called through a proxy this must revert, per ERC-1822, so that a
        // proxy can never be mistaken for an implementation.
        revert FeeEngine__NotThroughProxy();
    }

    /// @notice Upgrades the proxy to a new implementation and optionally runs
    ///         an initializer on it, atomically, in the same transaction.
    /// @dev Owner only, and only through the proxy. The assignment upgrades
    ///      with `data` encoding `FeeEngineV2.initializeV2(treasury)`, so the
    ///      fee and its treasury switch on in the very transaction that
    ///      installs V2; there is no window where V2 runs uninitialized.
    /// @param newImplementation Address of the new logic contract.
    /// @param data Calldata to delegatecall after upgrading, or empty bytes.
    function upgradeToAndCall(address newImplementation, bytes calldata data)
        external
        payable
        virtual
        onlyProxy
        onlyOwner
    {
        if (newImplementation == address(0)) revert FeeEngine__ZeroAddress();
        // Refuse implementations that do not speak UUPS.
        try FeeEngineV1(newImplementation).proxiableUUID() returns (bytes32 uuid) {
            if (uuid != IMPLEMENTATION_SLOT) revert FeeEngine__InvalidImplementation();
        } catch {
            revert FeeEngine__InvalidImplementation();
        }

        bytes32 slot = IMPLEMENTATION_SLOT;
        assembly {
            sstore(slot, newImplementation)
        }
        emit Upgraded(newImplementation);

        if (data.length > 0) {
            // Delegatecall so the initializer writes into proxy storage.
            (bool success, bytes memory returnData) = newImplementation.delegatecall(data);
            if (!success) {
                // Bubble up the initializer's revert reason unchanged.
                assembly {
                    revert(add(returnData, 0x20), mload(returnData))
                }
            }
        }
    }

    /*//////////////////////////////////////////////////////////////
                        BORROWER ACTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Locks collateral in the engine. Approve the proxy first.
    /// @param amountCollateral Collateral to deposit, 18-decimal units.
    function depositCollateral(uint256 amountCollateral) external moreThanZero(amountCollateral) nonReentrant {
        s_collateralDeposited[msg.sender] += amountCollateral;
        emit CollateralDeposited(msg.sender, amountCollateral);
        bool success = collateralToken.transferFrom(msg.sender, address(this), amountCollateral);
        if (!success) revert FeeEngine__TransferFailed();
    }

    /// @notice Mints stablecoins against deposited collateral.
    /// @dev The actual minting sits behind the internal virtual hook
    ///      {_mintStablecoin}: V1 mints fee-free, V2 overrides the hook to
    ///      charge the flat $1 fee. The external interface never changes, so
    ///      borrowers and front-ends notice nothing except the fee.
    /// @param amount Amount of stablecoins the borrower wants to receive.
    function mintDsc(uint256 amount) external moreThanZero(amount) nonReentrant {
        _mintStablecoin(msg.sender, amount);
    }

    /// @notice Deposits collateral and mints in a single transaction.
    /// @param amountCollateral Collateral to deposit, 18-decimal units.
    /// @param amountToMint Stablecoins to mint against it.
    function depositAndMint(uint256 amountCollateral, uint256 amountToMint)
        external
        moreThanZero(amountCollateral)
        moreThanZero(amountToMint)
        nonReentrant
    {
        s_collateralDeposited[msg.sender] += amountCollateral;
        emit CollateralDeposited(msg.sender, amountCollateral);
        bool success = collateralToken.transferFrom(msg.sender, address(this), amountCollateral);
        if (!success) revert FeeEngine__TransferFailed();
        _mintStablecoin(msg.sender, amountToMint);
    }

    /// @notice Repays stablecoin debt. Approve the proxy to pull it first.
    /// @param amount Stablecoins to burn, 18-decimal units.
    function burnDsc(uint256 amount) external moreThanZero(amount) nonReentrant {
        s_debt[msg.sender] -= amount;
        bool success = stablecoin.transferFrom(msg.sender, address(this), amount);
        if (!success) revert FeeEngine__TransferFailed();
        stablecoin.burn(amount);
        emit StablecoinBurned(msg.sender, amount);
    }

    /// @notice Withdraws collateral, provided the position stays healthy.
    /// @param amountCollateral Collateral to withdraw, 18-decimal units.
    function redeemCollateral(uint256 amountCollateral) external moreThanZero(amountCollateral) nonReentrant {
        s_collateralDeposited[msg.sender] -= amountCollateral;
        emit CollateralRedeemed(msg.sender, amountCollateral);
        bool success = collateralToken.transfer(msg.sender, amountCollateral);
        if (!success) revert FeeEngine__TransferFailed();
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    /*//////////////////////////////////////////////////////////////
                        VIEWS AND MATH
    //////////////////////////////////////////////////////////////*/

    /// @notice Converts a collateral amount to its dollar value.
    /// @dev 10 tokens at $2,000: the feed answers 2000e8, lifted by 1e10 to
    ///      2000e18, and (2000e18 * 10e18) / 1e18 = 20000e18 = $20,000.
    /// @param tokenAmount Collateral amount, 18-decimal units.
    /// @return Dollar value, 18-decimal units (1e18 = $1).
    function getUsdValue(uint256 tokenAmount) public view returns (uint256) {
        return (_getPrice18Decimals() * tokenAmount) / PRECISION;
    }

    /// @notice Dollar value of a user's deposited collateral.
    /// @param user Account to value.
    /// @return Dollar value, 18-decimal units.
    function getAccountCollateralValue(address user) public view returns (uint256) {
        return getUsdValue(s_collateralDeposited[user]);
    }

    /// @notice A user's health factor: (collateralValue * 50%) / debt.
    /// @dev 1e18 is the minimum; a debt-free user has infinite health.
    ///      In V2 the debt includes every $1 minting fee, so fees directly
    ///      (if slightly) reduce the health factor.
    /// @param user Account to check.
    /// @return Health factor in 18-decimal fixed point (1e18 = 1.0).
    function getHealthFactor(address user) external view returns (uint256) {
        return _healthFactor(user);
    }

    /// @notice Collateral a user has locked in the engine.
    /// @param user Account to read.
    /// @return Collateral amount, 18-decimal units.
    function getCollateralBalanceOf(address user) external view returns (uint256) {
        return s_collateralDeposited[user];
    }

    /// @notice Stablecoin debt a user owes, fees included after V2.
    /// @param user Account to read.
    /// @return Debt amount, 18-decimal units.
    function getDebtOf(address user) external view returns (uint256) {
        return s_debt[user];
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL LOGIC
    //////////////////////////////////////////////////////////////*/

    /// @notice The minting hook. V1: debt grows by exactly the amount minted
    ///         and the borrower receives all of it. No fee anywhere.
    /// @dev Virtual so {FeeEngineV2} can override precisely this behaviour
    ///      and nothing else. The health factor is checked after recording
    ///      the debt and before minting, so an over-limit mint creates
    ///      nothing and leaves no debt behind.
    /// @param user Borrower taking on the debt.
    /// @param amount Stablecoins the borrower receives.
    function _mintStablecoin(address user, uint256 amount) internal virtual {
        s_debt[user] += amount;
        _revertIfHealthFactorIsBroken(user);
        bool minted = stablecoin.mint(user, amount);
        if (!minted) revert FeeEngine__TransferFailed();
        emit StablecoinMinted(user, amount);
    }

    /// @dev The health factor formula described in {getHealthFactor}.
    function _healthFactor(address user) internal view returns (uint256) {
        uint256 debt = s_debt[user];
        if (debt == 0) return type(uint256).max;
        uint256 collateralValueInUsd = getAccountCollateralValue(user);
        uint256 collateralAdjustedForThreshold = (collateralValueInUsd * LIQUIDATION_THRESHOLD) / LIQUIDATION_PRECISION;
        return (collateralAdjustedForThreshold * PRECISION) / debt;
    }

    /// @dev Reverts with the would-be health factor when it is below 1.0.
    function _revertIfHealthFactorIsBroken(address user) internal view {
        uint256 userHealthFactor = _healthFactor(user);
        if (userHealthFactor < MIN_HEALTH_FACTOR) {
            revert FeeEngine__BreaksHealthFactor(userHealthFactor);
        }
    }

    /// @dev Reads the feed and lifts its 8-decimal answer to 18 decimals.
    function _getPrice18Decimals() internal view returns (uint256) {
        (, int256 answer,,,) = priceFeed.latestRoundData();
        if (answer <= 0) revert FeeEngine__InvalidPrice();
        return uint256(answer) * ADDITIONAL_FEED_PRECISION;
    }
}
