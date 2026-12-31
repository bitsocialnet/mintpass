# Launch checklist: 5chan Pass and Seedit Gold

What had to happen before the two passes went on sale, in order. Written 2026-11-14; both passes were deployed on 2026-12-31. [OPERATIONS.md](OPERATIONS.md) has the decisions in force and the plan for replacing a contract.

This file is public. Keep signer names, signer addresses and any private arrangements out of it.

## Where things stand

[launch-status.md](launch-status.md) is the status table: one row per claim, with the command that proves it. The [launch runbook](https://github.com/bitsocialnet/mintpass/blob/20cf7a199c0eda6e7e33f0d4ee18a8571d25a936/docs/DEPLOY-RUNBOOK.md) had the exact commands for the deploy, the checks after it, and the steps that pointed the apps at the new contracts.

## Decisions

Made on 2026-12-24. [OPERATIONS.md](OPERATIONS.md) has all of them, with what is still open.

- **Which Safe receives the proceeds.** One Safe for both passes, the Safe that BSIP-13 names as the `.bso` fee recipient: `0x442A54b2AFEe1db441Df5aA825059d663c96AA6E`. The payout can be handed over later (`proposePayout` then `acceptPayout`), but only by the current payout, so a Safe must sign the handover.
- **External audit.** The contract has not had one, and it launches without a paid audit. If a contract ever has to change, a second version is deployed and the first is declared no longer supported.
- **A pass BSIP** (still open). BSIP-18 already defines what a gate contract must satisfy. A separate BSIP for the purchase interface and the `balanceOf` expiry rule waits until after the first mainnet deployment.

## 1. Create the payout Safe

The payout Safe of both passes exists: its address is under "Decisions" above. Do not create another one for the launch. This section stays as the way to create and test a Safe, for example for a later payout handover.

A Safe is a wallet contract that needs several owners to sign before it does anything. It is created once at [app.safe.global](https://app.safe.global). Its address never changes; owners and the threshold can be changed later by the owners.

### 1a. Each signer prepares a key

1. Buy a hardware wallet directly from the manufacturer, never second hand.
2. Initialise it yourself. Write the recovery phrase on paper and store it somewhere other than the device. Never type it into a computer or photograph it.
3. Create a fresh Ethereum address on it. Do not use an address that has ever sent or received anything.
4. A signer who holds two keys uses two devices with two different recovery phrases, kept in different places.
5. Send your address to whoever creates the Safe, then confirm it over a second channel (a call, or a different app) by reading out the first and last six characters.

### 1b. Rehearse on Sepolia

Nobody loses money on a testnet, so do the whole thing there first.

1. Get Sepolia ETH from a faucet for one wallet.
2. Follow 1c on the Sepolia network with the real signer addresses.
3. Do the test in 1d. Every signer should sign at least once.

### 1c. Create the Safe on mainnet

1. Open [app.safe.global](https://app.safe.global) and connect a wallet that holds a little ETH for gas. This wallet only pays for creation. It does not have to be an owner.
2. Choose **Create new Safe**, name it, and select **Ethereum** as the network.
3. Add every owner address. Check each one character by character against what the signer confirmed.
4. Set the threshold (how many owners must sign).
5. Review, then pay the creation transaction.
6. Each signer opens app.safe.global, connects their hardware wallet and checks that the Safe appears with the right owners and threshold. Keep the Safe address for step 3, where it is the `PAYOUT_ADDRESS`. It does not go in the README's deployment table, which lists the pass contracts.

### 1d. Test it before it holds anything

1. Send a small amount of ETH to the Safe.
2. One owner creates a transaction in the Safe app that sends it back.
3. The other owners open the Safe app, check the recipient and amount on their hardware wallet screen, and sign. Signing is free; only the last step, **Execute**, costs gas.
4. Repeat with a second transaction so that every signer has signed once.

A signer who cannot complete the test must be replaced before the Safe is used.

## 2. Rehearse the deployment

These steps need no Safe on mainnet and can be done now.

1. `yarn install`, then `yarn test`, `yarn typecheck`, `yarn coverage`, `yarn test:fork`.
2. Deploy both passes to Sepolia with the Sepolia Safe as payout:

   ```sh
   DEPLOYMENT=5chan-pass PAYOUT_ADDRESS=<sepolia safe> DRY_RUN=0 yarn deploy --network sepolia
   ```

   The deployer key is read only from `DEPLOYER_PRIVATE_KEY`. Use a throwaway key that holds only Sepolia ETH.
3. Buy a pass on Sepolia and check that the payment arrives in the Sepolia Safe.
4. Verify the Sepolia contract on Etherscan (needs `ETHERSCAN_API_KEY`).

## 3. Deploy to mainnet

Done on 2026-12-31 for both passes. The [launch runbook](https://github.com/bitsocialnet/mintpass/blob/20cf7a199c0eda6e7e33f0d4ee18a8571d25a936/docs/DEPLOY-RUNBOOK.md) replaces the steps that were here: pre-flight, fork rehearsal, deployer key, dry run, deploy, on-chain checks, Etherscan verification, one real purchase and the deployment records, each with its exact command and what it must print. Do not follow an older copy of this section: its dry-run command had no `DRY_RUN=1`, and its deploy command put the key on the command line.

The script refuses to deploy a pass again only when it finds that pass's record in its own checkout, so both deployments come from the one clean clone the runbook sets up (deploy-4). A mistake in the parameters cannot be fixed afterwards; it needs a new deployment.

## 4. After deployment

- [x] mintpass.org: replace "Not deployed yet" with the addresses and Etherscan links.
- [x] Voting criteria on mainnet and the purchase pages of 5chan and Seedit.
- [ ] Posting without a captcha, once a ban follows the pass (decision 9 of [OPERATIONS.md](OPERATIONS.md)).
- [ ] README: add a "Deploy your own pass" section for other projects.
- [ ] Tor users: posting and uploading through Tor with the 5chan Pass.
- [ ] Update BSIP-13 and this file if the Safe details they describe have changed.

## Website (PR 29)

- [x] Bitsocial Forge Inc. attribution removed.
- [x] Rebuilt as a developer page: known implementations linking to each app's pass page, how it works, interface, deploy your own, link to BSIP-18.
- [ ] Commit the local `yarn start` preview scripts.
- [x] Deployed to Vercel. Pushes to `master` redeploy it.
