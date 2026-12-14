# Assignment 7 — Factory Contract

## Objective

Build a factory contract that launches a complete creator project — an
ERC-20 token, an ERC-721 NFT collection, and an NFT marketplace priced in
that token — in **one transaction**, records every project, and lets each
creator look up their own projects.

## What was built

- **`ProjectFactory`** (`src/ProjectFactory.sol`) — the factory. Its
  `createProject(tokenName, tokenSymbol, initialSupply, nftName, nftSymbol,
  nftPrice)` deploys all three project contracts, wires them together,
  records the project, and emits `ProjectCreated`. A `Project` struct stores
  `{creator, token, nft, marketplace, createdAt}`. Getters:
  `getProjectsByCreator(address)`, `getCreatorProjectCount(address)`,
  `getProjectCount()`, plus `getProject(index)` and `getAllProjects()` for
  the global registry.
- **`CreatorToken`** (`src/CreatorToken.sol`) — the creator's own ERC-20.
  The constructor takes name, symbol, initial supply, and the creator
  address, and mints the full initial supply **to the creator** (not to the
  factory). The creator is the owner and can mint more later.
- **`CreatorNft`** (`src/CreatorNft.sol`) — the creator's ERC-721 collection.
  Only its marketplace (the `minter`, set after deployment) can mint. The
  factory wires the minter and then transfers collection ownership to the
  creator.
- **`CreatorMarketplace`** (`src/CreatorMarketplace.sol`) — the project's
  shop. It sells NFTs at the creator-chosen `nftPrice`, paid in the
  creator's token, using the same approve-then-`buyNft()` flow as the class
  marketplace in Assignment 6.

## How it works, step by step

1. **Deploy the factory once.** It holds no projects yet and keeps no
   control over the projects it will launch.
2. **A creator launches a project in one call**, for example:
   `createProject("Hamza Coin", "HMZ", 1_000_000e18, "Hamza Art", "HART", 10e18)`.
   Inside that single transaction the factory:
   1. deploys `CreatorToken`, minting 1,000,000 HMZ straight to the creator;
   2. deploys `CreatorNft` ("Hamza Art", `HART`);
   3. deploys `CreatorMarketplace` bound to that token, that NFT, and the
      10 HMZ price;
   4. registers the marketplace as the NFT's only minter
      (`CreatorNft.setMarketplace`);
   5. transfers NFT collection ownership from the factory to the creator;
   6. records the `Project` in the global registry and in the creator's own
      list, and emits `ProjectCreated(creator, token, nft, marketplace,
      nftPrice)`.
3. **The creator distributes tokens** to their community with ordinary
   ERC-20 transfers.
4. **A buyer purchases:** approve the project's marketplace for the price
   (`CreatorToken.approve(marketplace, 10e18)`), then call
   `CreatorMarketplace.buyNft()`. The marketplace pulls the payment and
   mints the next NFT directly to the buyer — atomically, exactly like
   Assignment 6, but in the creator's own token at the creator's own price.
5. **Discovery:** `getProjectsByCreator(creator)` returns only that
   creator's projects; `getProjectCount()` and `getAllProjects()` expose the
   full registry a frontend would list. Every creator's project is fully
   independent — separate token, separate collection, separate shop.

## Files

| File | Purpose |
| --- | --- |
| `src/ProjectFactory.sol` | Factory: `createProject`, project registry, getters |
| `src/CreatorToken.sol` | Per-project ERC-20; initial supply minted to the creator |
| `src/CreatorNft.sol` | Per-project ERC-721; only its marketplace can mint |
| `src/CreatorMarketplace.sol` | Per-project shop; `buyNft()` at the creator's price |
| `test/ProjectFactory.t.sol` | Foundry test suite (6 tests) |
| `script/DeployProjectFactory.s.sol` | Deploys the factory |
| `README.md` | This document |

## Run the tests

From the repository root:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge test --match-path "assignments/07-*/test/*" -vvv
```

Expected result: **6 passed, 0 failed**, covering:

- one `createProject` call deploys all three contracts at distinct
  addresses, records them against the creator with the creation timestamp,
  wires the marketplace as NFT minter, hands collection ownership to the
  creator, and emits `ProjectCreated`;
- the creator receives the full initial token supply (the factory holds 0);
- an end-to-end purchase through the created marketplace: distribute tokens,
  approve the price, buy, `ownerOf(1)` is the buyer, payment sits in the
  marketplace, allowance back to 0;
- buying without approval through a factory-made marketplace reverts;
- two creators each find only their own projects while the global registry
  counts both, and supplies land with the right creators;
- one creator launching a second, independent project.

## Deploy and use it

Start a local chain in one terminal:

```bash
anvil
```

Deploy the factory from a second terminal (the key is Anvil's well-known
first test account — public, local use only):

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge script assignments/07-factory-contract/script/DeployProjectFactory.s.sol \
  --rpc-url http://127.0.0.1:8545 --broadcast \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

The script prints the factory address. Launch a project and inspect the
registry (replace `<FACTORY>` with the printed address; amounts are in
smallest units, so `1000000000000000000000000` is 1,000,000 tokens and
`10000000000000000000` is a 10-token NFT price):

```bash
KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
ME=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266

# Launch a complete project in one transaction
cast send <FACTORY> \
  "createProject(string,string,uint256,string,string,uint256)" \
  "Hamza Coin" "HMZ" 1000000000000000000000000 \
  "Hamza Art" "HART" 10000000000000000000 \
  --rpc-url http://127.0.0.1:8545 --private-key $KEY

# How many projects exist, and how many are mine?
cast call <FACTORY> "getProjectCount()(uint256)" --rpc-url http://127.0.0.1:8545
cast call <FACTORY> "getCreatorProjectCount(address)(uint256)" $ME \
  --rpc-url http://127.0.0.1:8545

# Read the first project record (creator, token, nft, marketplace, createdAt)
cast call <FACTORY> \
  "getProject(uint256)((address,address,address,address,uint256))" 0 \
  --rpc-url http://127.0.0.1:8545
```

The `ProjectCreated` event in the `createProject` receipt and the
`getProject(0)` record give the three new contract addresses. Buying from
the launched marketplace then follows the Assignment 6 flow: `approve` the
marketplace for `10000000000000000000` on the project token, then call
`buyNft()` on the project marketplace.

For a public testnet, deploy the factory with that network's RPC URL and a
funded testnet key from environment variables:

```bash
forge script assignments/07-factory-contract/script/DeployProjectFactory.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" --broadcast --private-key "$PRIVATE_KEY"
```

## Key concepts learned

- **The factory pattern:** one contract deploying and configuring other
  contracts, so users get a correctly wired system from a single call
  instead of three manual deployments.
- **Parameterised deployments:** each project gets its own names, symbols,
  supply, and price, while sharing the same audited contract code.
- **Constructor arguments vs `msg.sender`:** the token supply must go to the
  creator, so the creator address is passed explicitly — inside the factory,
  `msg.sender` of the token constructor would be the factory itself.
- **Resolving circular dependencies:** deploy token → NFT → marketplace,
  then set the minter, all inside the creation transaction.
- **Registries:** storing a `Project` struct per creator and globally makes
  "my projects" and "all projects" cheap, direct reads.
- **Ownership handover:** the factory wires the project, then gives control
  to the creator and keeps none for itself.

## Screenshot — proof it works

Real `forge test` run for this assignment — 6 passed, 0 failed:

![Assignment 07 test results](screenshots/07-factory-contract-tests.svg)

## Expected result

One `createProject` transaction produces a working token (supply held by the
creator), NFT collection (minter wired to the marketplace, owned by the
creator), and marketplace (selling at the creator's price); a buyer can
immediately approve and purchase an NFT through it; and each creator's
project list contains exactly their own projects. All 6 tests pass.
