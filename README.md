# Decentralized Freelance Escrow (Hardhat 3)

Trustless payment coordination between a Client and a Freelancer with an independent Arbiter resolving disputes – no centralized marketplace (e.g. Upwork / Fiverr) required.

## Overview
`FreelanceEscrow.sol` implements a minimal state machine for a single job:

States:
1. `Created` – Contract deployed, parties set.
2. `Funded` – Client deposits agreed ETH amount.
3. `WorkSubmitted` – Freelancer claims work delivered.
4. `Disputed` – Either party escalates before settlement.
5. `Paid` – Terminal state: funds released to freelancer OR refunded to client.

Actors:
- **Client** – Deposits funds, can approve payment, can raise dispute.
- **Freelancer** – Submits work, can raise dispute.
- **Arbiter (Owner)** – Deployer; resolves disputes in favor of either side.

Fund Flow Rules:
- Only the Client can call `approvePayment()` (after `WorkSubmitted`).
- Dispute can be raised from `Funded` or `WorkSubmitted` by Client or Freelancer.
- Only Arbiter can call `resolveDispute(payFreelancer)` once disputed.
- Resolution either pays Freelancer or refunds Client. Re-entrancy avoided by zeroing balance before transfer.

## Tech Stack
- Hardhat 3 (Solidity 0.8.28)
- Ethers v6, Chai

## File Layout
```
hardhat.config.ts              # Config + optimizer + custom paths
freelance-escrow/contracts/FreelanceEscrow.sol
freelance-escrow/test/FreelanceEscrow.test.js
```

## Quick setup (macOS)
Open a terminal in the project root and run:

```sh
# switch to Node 22 (install first if needed: `nvm install 22`)
nvm use 22

# install dependencies
npm install

# compile contracts
npx hardhat compile

# run tests
npx hardhat test
```

Expected tests:
- Happy path (deposit ➜ submitWork ➜ approvePayment).
- Access control negative (freelancer cannot approve).
- Invalid state negative (submitWork before funding).
- Dispute → refund to Client.
- Dispute → payout to Freelancer.

## Deployment (Local Hardhat Network)
Start a node (optional):
```bash
npx hardhat node
```
In a separate terminal deploy via a quick script (example):
```bash
npx hardhat console
// In console:
// const [arbiter, client, freelancer] = await ethers.getSigners();
// const Escrow = await ethers.getContractFactory("FreelanceEscrow");
// const escrow = await Escrow.deploy(client.address, freelancer.address);
// await escrow.waitForDeployment();
// escrow.getAddress();
```

## Deployment (Testnet Example: Sepolia)
1. Obtain RPC URL (Alchemy/Infura).
2. Export private key & RPC (DON'T commit):
```bash
export SEPOLIA_RPC_URL=https://eth-sepolia.example/
export PRIVATE_KEY=0xabc...
```
3. Extend `hardhat.config.ts` (network snippet):
```ts
networks: {
	sepolia: {
		url: process.env.SEPOLIA_RPC_URL,
		accounts: [process.env.PRIVATE_KEY]
	}
}
```
4. Write small deploy script then:
```bash
npx hardhat run scripts/deploy.js --network sepolia
```

## Security Notes
- Single-use escrow (one deposit). Extend for milestones by splitting logic or deploying per milestone.
- Re-entrancy guarded by zeroing `depositAmount` before transfer.
- Custom errors minimize gas usage vs revert strings.
- Arbiter trust: can only act after dispute; cannot steal funds mid-flow.

## Extensibility Ideas
- Add milestone array with partial approvals.
- Timeouts (auto-refund if freelancer inactive; auto-pay if client inactive after submission).
- Percentage-based arbiter fee.
- Off-chain metadata (IPFS hash of delivered work).

## License
MIT

