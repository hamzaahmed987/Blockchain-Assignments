# Deployment log — local Anvil run

Recorded run of the full demonstration on a local Anvil node
(chain ID 31337): deploy V1 behind the proxy, run a live escrow, upgrade
to V2 at the same address, use a V2 feature, and release the funds.
Take screenshots at the three marked points when demonstrating.

## 1. Deploy EscrowV1 + UUPS proxy 📸

```bash
anvil
forge script script/DeployEscrow.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --private-key <anvil-account-0-private-key> --broadcast
```

```text
EscrowV1 implementation: 0x5FbDB2315678afecb367f032d93F642f64180aa3
Escrow proxy (use this address): 0xe7f1725E7734CE288F8367e1Bb143E90bb3F0512
Owner (upgrade authority): 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
Version: 1
```

## 2. Create, deposit, accept — a live 2 ETH escrow 📸

Buyer = Anvil account 0, seller = account 1
(`0x70997970C51812dc3A010C7d01b50e0d17dc79C8`), arbitrator = account 2
(`0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC`).

```bash
cast send $PROXY "createEscrow(address,address,uint256,uint256)" \
  $SELLER $ARBITRATOR 2000000000000000000 $DEADLINE --rpc-url $RPC --private-key $BUYER_KEY
# status 1 (success), tx 0x9cc234f6b02ad4acf4b35ade4f22951ad684a6f2171365da3d463d3dc556d8b1

cast send $PROXY "depositFunds(uint256)" 1 --value 2ether \
  --rpc-url $RPC --private-key $BUYER_KEY
# status 1 (success), tx 0x8a0da8da6a0320322dcb9a7a0ea93c6f676a6ff792a05251d2a2e2382876a244

cast send $PROXY "acceptEscrow(uint256)" 1 --rpc-url $RPC --private-key $SELLER_KEY
# status 1 (success), tx 0x077fb84fa09d7a4966f34c3ee76c613bf6ad6103290adeec868ce924dec03ac7
```

State at this point: `version() = 1`, proxy balance = `2000000000000000000`
wei (2 ETH held in escrow), escrow #1 = Accepted.

## 3. Upgrade the live proxy V1 → V2 📸

```bash
PROXY_ADDRESS=$PROXY forge script script/UpgradeEscrow.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --private-key <owner-private-key> --broadcast
```

```text
Proxy: 0xe7f1725E7734CE288F8367e1Bb143E90bb3F0512
Version before upgrade: 1
Escrows before upgrade: 1
EscrowV2 implementation: 0xDc64a140Aa3E981100a9becA4E685f962f0cF6C9
Version after upgrade: 2
Escrows after upgrade: 1
```

Verified after the upgrade, same proxy address:
`version() = 2`, `escrowCount() = 1`, proxy balance still
`2000000000000000000` wei — the live escrow and its funds survived.

## 4. Use a V2 feature and finish the deal

```bash
cast send $PROXY "setEscrowTitle(uint256,string)" 1 "Laptop purchase" \
  --rpc-url $RPC --private-key $BUYER_KEY
# status 1 (success); escrowTitles(1) = "Laptop purchase"

cast send $PROXY "releaseFunds(uint256)" 1 --rpc-url $RPC --private-key $BUYER_KEY
# status 1 (success); seller balance = 10001999977586505850350 wei
# (10,000 ETH starting balance + 2 ETH escrow, minus gas)
```

## Tests

```text
forge test
Ran 21 tests for test/Escrow.t.sol:EscrowTest
Suite result: ok. 21 passed; 0 failed; 0 skipped
```
