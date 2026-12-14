# Assignment 18 — Collateral-Backed Stablecoin (DSC)

## Objective

Build a collateral-backed stablecoin in the style of Patrick Collins' Decentralized Stable Coin (DSC) project: users lock collateral, mint a dollar-pegged token against it, repay to unlock, and face liquidation if the collateral price falls too far. The system must stay solvent on its own, with no central operator deciding who gets liquidated — the 10% liquidation bonus pays strangers to do it.

## What was built

| File | Purpose |
| --- | --- |
| `src/DscToken.sol` | ERC-20 "Decentralized Stable Coin" (DSC), 18 decimals. Mint and burn are owner-only, and ownership belongs to the engine, so DSC can only be created against checked collateral. |
| `src/CollateralToken.sol` | ERC-20 standing in for WETH. Public `mint` so tests and demos can hand out collateral. |
| `src/MockPriceFeed.sol` | Chainlink AggregatorV3-style ETH/USD feed: `latestRoundData()` returns an 8-decimal answer, and `updateAnswer` moves the price to simulate market crashes. |
| `src/StablecoinEngine.sol` | The core: deposits, minting, burning, redeeming, liquidation, health-factor maths, reentrancy guard, custom errors and events. |
| `test/StablecoinEngineTest.t.sol` | 12 tests built around one worked example (below). |
| `script/DeployDscStablecoin.s.sol` | Deploys all four contracts and transfers DSC ownership to the engine. |

## How it works

### The peg and the backing rule

1 DSC is designed to be worth $1. DSC is never sold or given away: every DSC in existence is some borrower's debt, recorded in the engine. Debt must be **200% overcollateralized** — at least $2 of collateral per $1 of DSC. That rule is encoded as `LIQUIDATION_THRESHOLD = 50`: only 50% of the collateral's dollar value counts as backing.

### Health factor

```
healthFactor = (collateralValueInUsd × 50 / 100) / debt
```

The result is an 18-decimal fixed-point number: `2e18` means 2.0, `1e18` is the minimum allowed, and below `1e18` the position can be liquidated. A user with no debt has infinite health (`type(uint256).max`).

### Price precision

The feed answers with 8 decimals ($2,000 → `2000e8`), token amounts use 18. The engine multiplies the answer by `1e10` to lift it to 18 decimals, then:

```
getUsdValue(amount)          = price18 × amount / 1e18
getTokenAmountFromUsd(usd)   = usd × 1e18 / price18
```

So 10 tokens at $2,000 are worth exactly `20000e18` ($20,000), and $5,000 buys exactly 2.5 tokens. Both directions are asserted to the wei in the tests.

### Step by step

1. **Deposit** — approve the engine, then `depositCollateral(amount)`. The engine records the deposit and pulls the tokens.
2. **Mint** — `mintDsc(amount)` records the debt, checks the health factor is still ≥ 1.0, and only then mints. `depositAndMint` does both in one transaction.
3. **Repay** — approve the engine for DSC, then `burnDsc(amount)`. Debt and total supply shrink together.
4. **Withdraw** — `redeemCollateral(amount)` returns collateral, reverting if what remains would leave health factor below 1.0. `redeemForDsc` repays and withdraws in one call to close a position cleanly.
5. **Liquidate** — if a borrower's health factor drops below 1.0, anyone can call `liquidate(user, debtToCover)`: they repay part of the debt and receive collateral worth that amount **plus a 10% bonus** (`LIQUIDATION_BONUS = 10`). The liquidation reverts if the position was healthy, or if it would not improve the borrower's health factor.

### The worked example (exactly what the tests assert)

- Collateral price $2,000. Borrower deposits 10 tokens ($20,000), mints 5,000 DSC.
  Health factor = (20,000 × 50%) / 5,000 = **2.0**.
- The maximum mint against this deposit is 10,000 DSC (health factor exactly 1.0); 10,001 reverts.
- Price falls to $1,000: collateral $10,000, counted backing $5,000, health factor exactly **1.0** — on the boundary, not yet liquidatable, but minting or redeeming anything more reverts.
- Price falls to $900: collateral $9,000, counted backing $4,500, health factor 4,500 / 5,000 = **0.9**. Now liquidation opens.
- A liquidator covers 2,000 DSC. At $900 that buys 2.222… tokens; the 10% bonus adds 0.222…; the liquidator receives exactly **2.444444444444444444 tokens**.
- The borrower is left with 7.555… tokens ($6,800) against 3,000 DSC of debt: health factor (6,800 × 50%) / 3,000 = **1.1333…**, safely above 1 again. The liquidation restored the position instead of wiping it out — that is the design working as intended.

Other asserted flows: repaying half the debt doubles health factor from 2.0 to 4.0; redeeming 5 of 10 tokens lands health factor exactly on 1.0 while redeeming 6 reverts; closing a position returns debt and supply to zero; every entry point rejects zero amounts; only the engine can mint DSC.

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/18-*/test/*" -vvv
```

Expected result: **12 tests passed**, covering price conversions, deposit/mint, the minting limit, the $1,000 boundary, liquidation payout and health-factor recovery to the wei, burn/redeem flows, position closing, and zero-amount validation.

## Deploy and use

Deploy (the starting price defaults to $2,000; override with `DSC_INITIAL_PRICE_8_DECIMALS`):

```bash
forge script assignments/18-collateral-backed-stablecoin/script/DeployDscStablecoin.s.sol \
    --rpc-url $RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
```

Then, with the deployed addresses in environment variables, open a position with `cast`:

```bash
# Get collateral (the stand-in token mints freely), approve, deposit + mint
cast send $COLLATERAL "mint(address,uint256)" $MY_ADDRESS 10000000000000000000 --rpc-url $RPC_URL --account $MY_ACCOUNT
cast send $COLLATERAL "approve(address,uint256)" $ENGINE 10000000000000000000 --rpc-url $RPC_URL --account $MY_ACCOUNT
cast send $ENGINE "depositAndMint(uint256,uint256)" 10000000000000000000 5000000000000000000000 --rpc-url $RPC_URL --account $MY_ACCOUNT

# Read the position back: health factor should be 2000000000000000000 (2.0)
cast call $ENGINE "getHealthFactor(address)(uint256)" $MY_ADDRESS --rpc-url $RPC_URL
cast call $ENGINE "getAccountInformation(address)(uint256,uint256)" $MY_ADDRESS --rpc-url $RPC_URL

# Simulate a crash to $900 and watch the health factor fall to 0.9e18
cast send $FEED "updateAnswer(int256)" 90000000000 --rpc-url $RPC_URL --account $MY_ACCOUNT
cast call $ENGINE "getHealthFactor(address)(uint256)" $MY_ADDRESS --rpc-url $RPC_URL
```

## Screenshot — proof it works

Real `forge test` run for this assignment — 12 passed, 0 failed:

![Assignment 18 test results](screenshots/18-collateral-backed-stablecoin-tests.svg)

## Key concepts learned

- Overcollateralization as the peg mechanism: the stablecoin is safe because debt is always worth less than the collateral behind it, with a 2× buffer.
- Health factor as a single number that drives minting limits, withdrawal limits and liquidation eligibility.
- Liquidation incentives: a 10% bonus turns solvency-keeping into a profitable, permissionless job.
- Fixed-point precision discipline: lifting an 8-decimal Chainlink answer to 18 decimals so dollar values, debt and token amounts share one scale.
- Checks-effects-interactions plus a reentrancy guard around every token movement.
