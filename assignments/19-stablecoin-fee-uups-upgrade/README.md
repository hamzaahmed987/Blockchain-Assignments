# Assignment 19 — Custom Stablecoin-Minting Fee + UUPS Upgrade

## Objective

Take the collateral-backed stablecoin from Assignment 18 and make its engine **UUPS-upgradeable**, then use that upgradeability for a real product change: V1 mints fee-free; V2 charges a **flat $1 fee on every mint**, paid to a treasury. The upgrade must happen in place — same proxy address, same borrower positions, same token — with the fee switching on atomically.

## What was built

| File | Purpose |
| --- | --- |
| `src/FeeStablecoin.sol` | Dollar-pegged ERC-20 (FSC). Owner-only mint/burn; ownership belongs to the engine **proxy**, so minting rights survive the upgrade untouched. |
| `src/FeeCollateralToken.sol` | ERC-20 collateral (WETH stand-in), public mint for testing. |
| `src/FeeMockPriceFeed.sol` | AggregatorV3-style ETH/USD feed, 8-decimal answers, settable price. |
| `src/FeeEngineV1.sol` | V1 engine: initialize-once setup, deposit / fee-free mint / burn / redeem, health factor with the 50% threshold, `proxiableUUID`, owner-only `upgradeToAndCall`, and the virtual `_mintStablecoin` hook V2 overrides. |
| `src/FeeEngineV2.sol` | V2 engine: inherits V1's storage layout exactly, adds the `initializeV2(treasury)` reinitializer and overrides the mint hook to charge the flat `1e18` fee. |
| `src/FeeEngineProxy.sol` | Minimal ERC-1967 proxy: holds all state, delegatecalls the current implementation, initializes V1 in its constructor. |
| `test/FeeEngineUpgradeTest.t.sol` | 10 tests walking V1 → position → upgrade → V2 fee, with exact numbers. |
| `script/DeployFeeEngine.s.sol` | Deploys V1 behind the proxy; with `FEE_TREASURY_ADDRESS` set it also performs the V2 upgrade in the same run. |

## How it works

### UUPS in one paragraph

Users always call the **proxy address**. The proxy holds every byte of state (collateral balances, debts, owner) and `delegatecall`s into the current implementation for logic, so `msg.sender` and storage are the proxy's. The implementation address lives in the ERC-1967 slot (`0x360894…bbc`). In UUPS, `upgradeToAndCall` is part of the implementation itself: it checks the caller is the owner, asks the candidate implementation for its `proxiableUUID()` (ERC-1822) to refuse non-upgradeable targets, rewrites the slot, and delegatecalls optional initializer data — all in one transaction. Because state never moves, positions survive upgrades exactly; because the stablecoin's owner is the proxy, minting rights survive too.

### V1: fee-free minting

`initialize(stablecoin, collateral, priceFeed)` runs once inside the proxy deployment and sets version 1 (the bare implementation is locked by setting its own version to the maximum in its constructor, so it can never be initialized directly). Minting sits behind an internal virtual hook:

```solidity
function _mintStablecoin(address user, uint256 amount) internal virtual {
    s_debt[user] += amount;                 // debt = amount received
    _revertIfHealthFactorIsBroken(user);    // (collateral × 50%) / debt ≥ 1
    stablecoin.mint(user, amount);
}
```

The `treasury` storage slot already exists in V1, unused and zero, so V2 can start using it without shifting any existing variable.

### The upgrade

The owner deploys `FeeEngineV2` and calls, on the proxy:

```solidity
upgradeToAndCall(address(implementationV2),
                 abi.encodeCall(FeeEngineV2.initializeV2, (treasury)))
```

`initializeV2` is a reinitializer: it only runs when the stored version is exactly 1, sets the treasury, and bumps the version to 2 — so it can never run twice, and the fee never exists without a treasury to receive it. Non-owner upgrade attempts revert.

### V2: the flat $1 fee

V2 overrides only the mint hook:

```solidity
s_debt[user] += amount + MINT_FEE;   // MINT_FEE = 1e18 = $1
_revertIfHealthFactorIsBroken(user);
stablecoin.mint(user, amount);       // borrower receives the amount
stablecoin.mint(treasury, MINT_FEE); // treasury receives exactly $1
```

The fee is real debt: it counts in the health factor and must be repaid to fully close a position. Everything else — deposits, burns, redemptions, health-factor maths — is inherited from V1 unchanged.

## The worked example (exactly what the tests assert)

1. Collateral at $2,000. Under **V1**, the borrower deposits 10 tokens ($20,000) and mints 5,000. Treasury balance **0**, debt 5,000, health factor (20,000 × 50%) / 5,000 = **2.0**, `version()` = 1.
2. The owner upgrades to **V2** with a treasury. Afterwards: same proxy address, collateral still **10**, debt still **5,000**, health factor still **2.0**, `version()` = 2, treasury set. Nothing was migrated; the state simply never moved.
3. The borrower mints **100** more. Treasury receives exactly **1e18**, borrower receives exactly 100, debt rises by exactly **101** to **5,101**. Health factor = 10,000 / 5,101 ≈ **1.9604** — strictly lower than the no-fee 10,000 / 5,100, proving the fee debt is inside the health-factor maths.
4. Every mint pays: two mints of 1 send 2e18 total to the treasury and add 4 to the debt.
5. The fee counts towards the borrowing limit: against 1 token ($2,000, counted backing $1,000), minting 1,000 reverts because debt would be 1,001 (health factor 1000/1001 < 1), while minting 999 succeeds with debt exactly 1,000 and health factor exactly 1.0.
6. Guards: non-owner upgrade reverts; `initialize` twice reverts; `initializeV2` twice reverts; burn and redeem keep working through the same proxy after the upgrade.

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/19-*/test/*" -vvv
```

Expected result: **10 tests passed**, covering fee-free V1 minting, initializer guards, position preservation across the upgrade to the wei, owner-only upgrades, the exact $1 fee split (100 / 1e18 / +101 debt), per-mint charging, the fee inside the borrowing limit, and post-upgrade burn/redeem.

## Deploy and use

Deploy V1 behind the proxy (starting price defaults to $2,000, override with `FEE_INITIAL_PRICE_8_DECIMALS`):

```bash
forge script assignments/19-stablecoin-fee-uups-upgrade/script/DeployFeeEngine.s.sol \
    --rpc-url $RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
```

Setting `FEE_TREASURY_ADDRESS` in the environment makes the same script continue straight into the V2 upgrade. To upgrade a live V1 deployment later, deploy `FeeEngineV2` and call the proxy as the owner:

```bash
# Encode initializeV2(treasury) as the upgrade data, then upgrade atomically
INIT_V2_DATA=$(cast calldata "initializeV2(address)" $TREASURY)
cast send $PROXY "upgradeToAndCall(address,bytes)" $IMPLEMENTATION_V2 $INIT_V2_DATA \
    --rpc-url $RPC_URL --account $OWNER_ACCOUNT

# Confirm the new version and treasury, then mint and watch the $1 fee land
cast call $PROXY "version()(uint256)" --rpc-url $RPC_URL
cast call $PROXY "treasury()(address)" --rpc-url $RPC_URL
cast send $PROXY "mintDsc(uint256)" 100000000000000000000 --rpc-url $RPC_URL --account $MY_ACCOUNT
cast call $STABLECOIN "balanceOf(address)(uint256)" $TREASURY --rpc-url $RPC_URL
```

## Screenshot — proof it works

Real `forge test` run for this assignment — 10 passed, 0 failed:

![Assignment 19 test results](screenshots/19-stablecoin-fee-uups-upgrade-tests.svg)

## Key concepts learned

- UUPS mechanics: ERC-1967 slot, delegatecall state separation, `proxiableUUID`, and why the upgrade function living in the implementation demands the compatibility check.
- Initializers instead of constructors, version-guarded reinitializers, and locking the bare implementation.
- Storage-layout discipline: V2 inherits V1 so positions are preserved byte-for-byte, and pre-allocating the `treasury` slot in V1 avoids layout shifts.
- Designing for upgrade: one virtual hook (`_mintStablecoin`) turns a product change — a flat minting fee — into a small, auditable override.
- Fees as debt: charging the fee into the borrower's debt keeps the stablecoin fully backed and makes the health factor honest.
