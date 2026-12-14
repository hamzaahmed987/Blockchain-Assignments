# Blockchain & Smart Contract Development — Assignments

All 21 assignments from the **Blockchain & Smart Contract Development**
assignment list (prepared by Muhammad Sameer), built one by one as a single
[Foundry](https://book.getfoundry.sh/) project. Every assignment has its own
folder with commented contracts, a full test suite, deployment scripts where
they apply, and a README that explains the concept, how the code works, and
the exact commands to run it.

**Author:** Hamza Ahmed ([@hamzaahmed987](https://github.com/hamzaahmed987))

## The assignments

| # | Assignment | What it covers |
|---|------------|----------------|
| 01 | [Blockchain fundamentals](assignments/01-blockchain-fundamentals/) | Tracing a Bitcoin payment wallet → mempool → nodes → miners → confirmed block, and how Ethereum extends the model with smart contracts |
| 02 | [Solidity programming](assignments/02-solidity-programming/) | `SimpleStorage`: storing and updating a value, events, reading state vs sending a transaction |
| 03 | [Fund Me contract](assignments/03-fund-me/) | Accepting ETH contributions, recording funders, owner-only withdrawal |
| 04 | [ERC-20 token](assignments/04-erc20-token/) | A fungible token from scratch: `transfer`, `approve`, `transferFrom` with a limited allowance |
| 05 | [ERC-721 NFT](assignments/05-erc721-nft/) | Minting two NFTs with distinct token IDs, transferring one, checking `ownerOf` |
| 06 | [NFT marketplace](assignments/06-nft-marketplace/) | The class minting marketplace: approve 5 ERC-20 tokens, pay, receive a newly minted NFT |
| 07 | [Factory contract](assignments/07-factory-contract/) | Deploying a token, NFT collection and marketplace in one transaction, recorded per creator |
| 08 | [Foundry development, testing, and deployment](assignments/08-foundry-development/) | Forge build/test (success + revert), Anvil deployment, Cast reads, testnet deployment script |
| 09 | [Decentralized lottery](assignments/09-decentralized-lottery/) | Test-USDC entries, Chainlink Automation to start the draw, Chainlink VRF to pick the winner |
| 10 | [Multisignature wallet](assignments/10-multisignature-wallet/) | 3 owners, 2 distinct approvals required, each payment executes exactly once |
| 11 | [EIP-191 — Signed data](assignments/11-eip191-signed-data/) | Signing a plain-text message and recovering the signer on-chain |
| 12 | [EIP-712 — Typed structured data](assignments/12-eip712-typed-data/) | Signing a payment message with a domain (chain + verifying contract) and verifying on-chain |
| 13 | [EIP-3009 — Transfer with authorization](assignments/13-eip3009-transfer-with-authorization/) | A signed transfer submitted by a second wallet that pays the gas; usable only once |
| 14 | [Low-level call — `call()`](assignments/14-low-level-call/) | Contract A calls contract B, checks the success flag, decodes return data, inspects B's storage |
| 15 | [Delegate call — `delegatecall()`](assignments/15-delegatecall/) | Running B's code against A's storage with matching layouts; which `msg.sender` the code sees |
| 16 | [UUPS upgradeable proxy](assignments/16-uups-upgradeable-proxy/) | A counter behind a UUPS proxy, upgraded to V2 at the same address with state preserved |
| 17 | [Wrapped Ethereum (WETH)](assignments/17-wrapped-ethereum/) | Wrapping ETH 1:1 into an ERC-20 and unwrapping part of the balance |
| 18 | [Collateral-backed stablecoin](assignments/18-collateral-backed-stablecoin/) | The Patrick Collins project: collateral, price feed, health factor, liquidation |
| 19 | [Stablecoin-minting fee + UUPS upgrade](assignments/19-stablecoin-fee-uups-upgrade/) | Flat $1 minting fee to the treasury, introduced by upgrading the engine V1 → V2 behind a proxy |
| 20 | [Chainlink CCIP token bridge](assignments/20-chainlink-ccip-bridge/) | Sending test tokens between two chains with CCIP, traced by message ID |
| 21 | [Custom cross-chain bridge](assignments/21-custom-cross-chain-bridge/) | Burn on source, authorized backend relayer, mint on destination, each transfer processed once |

## Repository structure

```text
assignments/
  01-blockchain-fundamentals/   README.md (theory)
  02-solidity-programming/
    README.md                   objective, explanation, commands
    src/SimpleStorage.sol       commented contract code
    test/SimpleStorage.t.sol    Foundry tests
    script/DeploySimpleStorage.s.sol
  ...                           same layout for every assignment
  shared/
    TestBase.sol                assertion helpers + cheatcode interface
    ScriptBase.sol              deployment-script base
foundry.toml                    one config for the whole course
```

Each assignment is self-contained: its contracts, tests and scripts live in
its own folder and import nothing from other assignments. The only shared
code is the test/script base in `assignments/shared/`, so the project
compiles with **no external Solidity libraries** — every token, proxy and
interface in here is written out in full so it can be read and learned from.

## Getting started

Install Foundry:

```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

Clone and run the full test suite — this compiles every assignment and runs
all **187 tests**:

```bash
git clone https://github.com/hamzaahmed987/Blockchain-Assignments.git
cd Blockchain-Assignments
forge test -vvv
```

Run a single assignment's tests by matching its folder:

```bash
forge test --match-path "assignments/02-*/test/*" -vvv   # assignment 02
forge test --match-path "assignments/09-*/test/*" -vvv   # assignment 09
```

Format the code:

```bash
forge fmt
```

## Deploying

Every code assignment (02–21) ships a deployment script, and they all
deploy the same way.
Locally, against [Anvil](https://book.getfoundry.sh/anvil/) (Foundry's local
chain):

```bash
anvil   # terminal 1: local chain on http://127.0.0.1:8545

# terminal 2
forge script assignments/08-foundry-development/script/DeployFoundryCounter.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 \
  --broadcast
```

That key is Anvil's well-known first **test** account — for local use only.
For a testnet such as Sepolia, keep secrets in environment variables and
never commit them:

```bash
export SEPOLIA_RPC_URL="https://..."        # your RPC provider URL
export PRIVATE_KEY="0x..."                  # testnet wallet key, test ETH only

forge script assignments/08-foundry-development/script/DeployFoundryCounter.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" \
  --private-key "$PRIVATE_KEY" \
  --broadcast --verify
```

Each assignment README lists the exact script path, environment variables
and follow-up `cast` commands for that assignment. Assignments that talk to
external networks (09 Chainlink Automation/VRF, 20 Chainlink CCIP, 21 the
relayer bridge) document where every address and ID comes from and read
them from environment variables.

## Projects

Standalone practical projects, each with its own Foundry setup:

| Project | What it covers |
|---------|----------------|
| [Escrow smart contract using upgradeable proxy](projects/escrow-upgradeable-proxy/) | Buyer / seller / arbitrator escrow (create, deposit, accept, release, dispute, resolve, refund) behind an OpenZeppelin UUPS proxy, deployed with Foundry and upgraded live from V1 to V2 — 21 tests |

## Notes

- Solidity `0.8.26`, optimizer on (200 runs), MIT licensed.
- Contracts are written for learning and testnet use: clear structure,
  custom errors, events on every state change, and comments explaining why
  each step exists.
- Assignment list prepared by Muhammad Sameer; implementations by Hamza Ahmed.
