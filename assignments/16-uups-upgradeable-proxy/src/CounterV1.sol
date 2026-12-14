// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title IUupsProxiable
/// @notice The ERC-1822 interface a UUPS implementation exposes so a proxy
///         (or an upgrading implementation) can verify it is talking to a
///         UUPS-compatible contract before pointing at it.
/// @dev Declared here, next to the implementation that satisfies it, so the
///      assignment needs no external library.
interface IUupsProxiable {
    /// @notice Returns the ERC-1967 implementation storage slot.
    /// @return The slot this implementation expects the proxy to use.
    function proxiableUUID() external view returns (bytes32);
}

/// @title UupsCounterV1
/// @notice Version 1 of an upgradeable counter, built for the UUPS pattern.
/// @dev In UUPS (ERC-1822), the *implementation* contract contains the
///      upgrade logic, and the proxy is a minimal forwarder. Users always
///      talk to the proxy address; the proxy delegatecalls into this code,
///      so every variable below actually lives in the proxy's storage.
///
///      Three consequences shape this contract:
///
///      1. No constructor state: a constructor would initialise the
///         implementation's own storage, not the proxy's. {initialize}
///         plays the constructor's role and runs through the proxy once.
///      2. Storage layout is permanent: V2 must keep these variables in the
///         same order and types, and may only append new ones. The data
///         sits in the proxy and must still make sense after the upgrade.
///      3. The upgrade function lives here, so access control on it is
///         critical: whoever can call {upgradeToAndCall} controls the
///         contract. Only `owner` may.
contract UupsCounterV1 is IUupsProxiable {
    /// @notice The ERC-1967 implementation slot:
    ///         `bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1)`.
    /// @dev A pseudorandom slot far away from the sequential slots (0, 1, 2…)
    ///      that Solidity assigns to state variables, so the proxy's
    ///      bookkeeping can never collide with application storage.
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    /// @notice Thrown when {initialize} is called a second time.
    error AlreadyInitialized();

    /// @notice Thrown when a non-owner tries to upgrade.
    /// @param caller The address that attempted the upgrade.
    error NotOwner(address caller);

    /// @notice Thrown when {upgradeToAndCall} is called directly on the
    ///         implementation instead of through the proxy. Upgrading the
    ///         implementation's own slot would be meaningless and dangerous.
    error OnlyThroughProxy();

    /// @notice Thrown when {proxiableUUID} is called through a proxy.
    ///         ERC-1822 requires the answer to come from the implementation
    ///         contract itself.
    error CalledThroughProxy();

    /// @notice Thrown when the proposed new implementation does not report
    ///         the ERC-1967 slot from {proxiableUUID}, i.e. it is not a
    ///         UUPS implementation and upgrading to it could brick the proxy.
    /// @param newImplementation The rejected implementation address.
    error NotUupsImplementation(address newImplementation);

    /// @notice Emitted when the proxy is pointed at a new implementation.
    /// @param newImplementation The implementation now in use.
    event Upgraded(address indexed newImplementation);

    /// @notice Emitted when the counter value changes.
    /// @param newValue The value after the change.
    event ValueChanged(uint256 newValue);

    /// @notice Slot 0: the only address allowed to upgrade. Set once by
    ///         {initialize} (through the proxy, so it lands in proxy storage).
    address public owner;

    /// @notice Slot 1: the counter value. This is the state that must
    ///         survive the upgrade from V1 to V2 untouched.
    uint256 public value;

    /// @notice Slot 2: whether {initialize} has already run. Guards against
    ///         anyone re-initialising the proxy and seizing ownership.
    bool public initialized;

    /// @dev The implementation's own address, baked into its bytecode.
    ///      Comparing `address(this)` against it tells the code whether it is
    ///      running directly (equal) or through a proxy via delegatecall
    ///      (address(this) is the proxy). Immutables live in bytecode, not
    ///      storage, so they are safe to use behind a proxy.
    address private immutable _self;

    /// @notice Locks the implementation itself against initialisation.
    /// @dev Setting `initialized` here only affects this contract's own
    ///      storage. The proxy has separate storage, so {initialize} can
    ///      still run exactly once through the proxy. Without this lock, an
    ///      attacker could initialise the bare implementation, become its
    ///      owner, and abuse its upgrade function.
    constructor() {
        _self = address(this);
        initialized = true;
    }

    /// @notice Initialises the counter. Runs once, through the proxy, in
    ///         place of a constructor.
    /// @param ownerAddress The address that will own (and may upgrade) the proxy.
    /// @param initialValue The starting counter value.
    function initialize(address ownerAddress, uint256 initialValue) external {
        if (initialized) revert AlreadyInitialized();
        initialized = true;
        owner = ownerAddress;
        value = initialValue;
        emit ValueChanged(initialValue);
    }

    /// @notice Sets the counter to `newValue`.
    /// @param newValue The value to store.
    function setValue(uint256 newValue) external {
        value = newValue;
        emit ValueChanged(newValue);
    }

    /// @notice Increases the counter by one.
    function increment() external {
        value += 1;
        emit ValueChanged(value);
    }

    /// @notice The implementation version. V2 overrides this to return 2,
    ///         which makes the upgrade directly observable through the proxy.
    /// @return The version number, 1 for this implementation.
    function version() external pure virtual returns (uint256) {
        return 1;
    }

    /// @notice ERC-1822: reports the ERC-1967 slot this implementation uses.
    /// @dev Reverts when called through a proxy, as ERC-1822 requires: the
    ///      answer must come from the implementation itself, otherwise a
    ///      proxy could be tricked into vouching for a bad upgrade target.
    /// @return The ERC-1967 implementation storage slot.
    function proxiableUUID() external view override returns (bytes32) {
        if (address(this) != _self) revert CalledThroughProxy();
        return IMPLEMENTATION_SLOT;
    }

    /// @notice Upgrades the proxy to `newImplementation`, optionally running
    ///         an initialisation/migration call in the same transaction.
    /// @dev This is the heart of UUPS: the upgrade logic lives in the
    ///      implementation, executed through the proxy via delegatecall, so
    ///      writing the ERC-1967 slot here rewrites the *proxy's* slot and
    ///      every future call to the proxy address runs the new code.
    ///
    ///      Safety checks, in order:
    ///      1. Must be running through a proxy, not on the implementation.
    ///      2. Caller must be the owner recorded in proxy storage.
    ///      3. The new implementation must prove UUPS compatibility via
    ///         {proxiableUUID}, so the proxy can never be pointed at a
    ///         contract that lacks upgrade logic (which would freeze it).
    /// @param newImplementation The V2 (or later) implementation contract.
    /// @param data Optional call data delegatecalled into the new
    ///        implementation after the switch (e.g. a migration function).
    ///        Pass empty bytes when no migration is needed.
    function upgradeToAndCall(address newImplementation, bytes calldata data) external payable {
        if (address(this) == _self) revert OnlyThroughProxy();
        if (msg.sender != owner) revert NotOwner(msg.sender);

        // Verify the upgrade target before trusting it. A try/catch turns
        // "function missing / call failed" into our own clear error.
        try IUupsProxiable(newImplementation).proxiableUUID() returns (bytes32 slot) {
            if (slot != IMPLEMENTATION_SLOT) revert NotUupsImplementation(newImplementation);
        } catch {
            revert NotUupsImplementation(newImplementation);
        }

        // Point the proxy at the new implementation. Because this code runs
        // via delegatecall, `sstore` writes into the proxy's storage.
        assembly {
            sstore(IMPLEMENTATION_SLOT, newImplementation)
        }
        emit Upgraded(newImplementation);

        // Optional migration call, executed in the proxy's context against
        // the new code. Failure bubbles up and reverts the whole upgrade,
        // so the proxy is never left half-migrated.
        if (data.length > 0) {
            (bool success, bytes memory returnData) = newImplementation.delegatecall(data);
            if (!success) {
                assembly {
                    revert(add(returnData, 0x20), mload(returnData))
                }
            }
        }
    }
}
