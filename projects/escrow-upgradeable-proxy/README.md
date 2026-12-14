# Escrow Smart Contract Using Upgradeable Proxy (UUPS)

**Student:** Hamza Ahmed
**Student ID:** _[add your student ID here]_
**GitHub:** [@hamzaahmed987](https://github.com/hamzaahmed987)
**Course:** Solidity & Blockchain Development — Practical Assignment

An escrow system in Solidity, deployed behind an **OpenZeppelin UUPS
upgradeable proxy** with **Foundry**, then upgraded live from **V1 to V2**
without moving a single escrow or a single wei.

---

## Short explanation of the project

An **escrow** solves a trust problem: a buyer does not want to pay before
receiving the goods, and a seller does not want to ship before being paid.
The escrow contract sits in the middle and **holds the buyer's money**
until the agreed conditions are fulfilled. Neither side can take the money
alone — it is released to the seller when the buyer confirms delivery, or
refunded to the buyer if the deal falls through.

The contract is **upgradeable** using the **UUPS proxy pattern**: users
always talk to one permanent **proxy** address, which delegatecalls into
the current **implementation** contract. All state (escrows and balances)
lives in the proxy, so the owner can later point the proxy at a new
implementation (V2) with new features, while every existing escrow keeps
working at the same address.

## The three roles

| Role | Who they are | What they can do |
|------|--------------|------------------|
| **Buyer** | Pays for goods/service | Create escrow, deposit funds, release funds, raise dispute, reclaim after deadline, cancel unfunded escrow |
| **Seller** | Delivers goods/service | Accept escrow, raise dispute, refund buyer voluntarily |
| **Arbitrator** | Trusted third party | Resolve a dispute: pay the seller **or** refund the buyer |

Buyer, seller and arbitrator must be three different addresses — the
arbitrator can never be one of the two sides arguing.

## How an escrow flows

```text
                 depositFunds()        acceptEscrow()       releaseFunds()
  createEscrow() ─────────────► Funded ─────────────► Accepted ─────────────► Released
       │                          │                       │            (seller paid)
       │ cancelEscrow()           │ raiseDispute()        │ raiseDispute()
       ▼                          ▼                       ▼
   Cancelled                   Disputed ◄─────────────────┘
                                  │ resolveDispute(true)  ──► Released (seller paid)
                                  │ resolveDispute(false) ──► Refunded (buyer repaid)
  Funded ── refundBuyer() ──► Refunded
             (seller refunds voluntarily, or buyer reclaims
              after the deadline if the seller never accepted)
```

### Implemented functionalities

| Requirement | Function | Who |
|-------------|----------|-----|
| Create Escrow | `createEscrow(seller, arbitrator, amount, deadline)` | Buyer |
| Deposit funds | `depositFunds(escrowId)` — exact amount only | Buyer |
| Accept Escrow | `acceptEscrow(escrowId)` | Seller |
| Release funds to the seller | `releaseFunds(escrowId)` | Buyer |
| Raise a dispute | `raiseDispute(escrowId)` | Buyer or Seller |
| Resolve a dispute | `resolveDispute(escrowId, releaseToSeller)` | Arbitrator |
| Refund the buyer | `refundBuyer(escrowId)` | Seller anytime, or Buyer after deadline |
| UUPS Upgradeable Proxy (OpenZeppelin) | `UUPSUpgradeable` + `ERC1967Proxy`, owner-only `_authorizeUpgrade` | Owner |
| Deploy using Foundry | `script/DeployEscrow.s.sol` | — |
| Second implementation + upgrade V1 → V2 | `src/EscrowV2.sol` + `script/UpgradeEscrow.s.sol` | Owner |
| Test cases | `test/Escrow.t.sol` — 21 tests | — |

Safety details worth demonstrating: exact-amount deposits, custom errors
for every broken rule, state updated before every transfer
(checks-effects-interactions), `ReentrancyGuard` on all money-moving
functions, the implementation contract locked with `_disableInitializers()`,
and a disputed escrow frozen until the arbitrator decides.

## What V2 adds (the upgrade demonstration)

`EscrowV2` inherits V1 and appends new storage safely (nothing reordered):

1. **`setEscrowTitle(escrowId, title)`** — buyer labels a deal, e.g. "Laptop purchase".
2. **`extendDeadline(escrowId, newDeadline)`** — buyer gives the seller more time.
3. **`version()`** now returns `2`, so anyone can verify the upgrade on-chain.

The upgrade test creates and funds an escrow under V1, upgrades, then
proves the escrow, its state and its 2 ETH are all still there under V2 —
and completes the release with the new code.

## Project structure

```text
escrow-upgradeable-proxy/
  src/
    EscrowV1.sol          Escrow logic, version 1 (UUPS + Ownable + ReentrancyGuard)
    EscrowV2.sol          Version 2: titles + deadline extension
  script/
    DeployEscrow.s.sol    Deploy V1 implementation + ERC1967 proxy, initialize
    UpgradeEscrow.s.sol   Deploy V2 and upgrade the live proxy (upgradeToAndCall)
  test/
    Escrow.t.sol          21 tests: lifecycle, disputes, refunds, upgrade
  docs/
    deployment-log.md     Recorded local deployment + upgrade run
  foundry.toml
  remappings.txt
```

## Setup

```bash
# Install Foundry (https://book.getfoundry.sh/getting-started/installation)
curl -L https://foundry.paradigm.xyz | bash && foundryup

# Install dependencies (OpenZeppelin v5.1.0 + forge-std)
forge install OpenZeppelin/openzeppelin-contracts-upgradeable@v5.1.0
forge install OpenZeppelin/openzeppelin-contracts@v5.1.0
forge install foundry-rs/forge-std@v1.9.4
```

## Compile and test

```bash
forge build
forge test -vvv
# 21 passed; 0 failed
```

## Deploy locally (Anvil) — screenshot points marked 📸

```bash
# Terminal 1: local blockchain
anvil

# Terminal 2: deploy V1 behind the proxy
forge script script/DeployEscrow.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 \
  --broadcast
# 📸 Screenshot 1: implementation + proxy addresses, Version: 1
```

Then create, fund and accept an escrow with `cast` (buyer = Anvil account 0,
seller = account 1, arbitrator = account 2), and upgrade:

```bash
export PROXY_ADDRESS=<proxy address printed above>

# 📸 Screenshot 2: createEscrow / depositFunds / acceptEscrow transactions
#    (exact cast commands are in docs/deployment-log.md)

forge script script/UpgradeEscrow.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 \
  --broadcast
# 📸 Screenshot 3: Version before upgrade: 1 → Version after upgrade: 2,
#    same proxy address, escrow count and balance preserved
```

> The private key above is Anvil's well-known local test account 0 — it
> holds no real funds. Never use it on a live network; use your own
> wallet key via environment variable for testnet/mainnet deployments.

A complete recorded run of exactly these steps (addresses, transaction
hashes, balances before/after upgrade) is in
[docs/deployment-log.md](docs/deployment-log.md).

## Screenshots

Successful deployment and transactions from the recorded local run
(PNG versions in [docs/screenshots/](docs/screenshots/)):

**1. Deploy EscrowV1 behind the UUPS proxy**
![Deploy V1 proxy](docs/screenshots/01-deploy-v1-proxy.svg)

**2. Create escrow, deposit 2 ETH, seller accepts**
![Create deposit accept](docs/screenshots/02-create-deposit-accept.svg)

**3. Upgrade the live proxy V1 → V2 — same address, funds preserved**
![Upgrade to V2](docs/screenshots/03-upgrade-to-v2.svg)

**4. V2 feature (escrow title) and release funds to the seller**
![V2 title and release](docs/screenshots/04-v2-title-and-release.svg)

**5. Test suite — 21 passed, 0 failed**
![Tests](docs/screenshots/05-tests-21-passed.svg)

## Objective covered

Escrow smart contracts and fund management (roles, states, disputes,
refunds), plus upgrading a live contract with the UUPS proxy pattern —
deployed, tested and upgraded with Foundry and OpenZeppelin.
