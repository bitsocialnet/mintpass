# Deploy runbook: 5chan Pass and Seedit Gold on Ethereum mainnet

Written 2026-12-22 and 2026-12-23 for the maintainer who deploys; step 0 records the decisions of 2026-12-24. [LAUNCH.md](LAUNCH.md) is the checklist. This file is the exact commands, in order, with what each one must print. [launch-status.md](launch-status.md) records which checks were run before the deploy and what they printed. [DEPLOYER-REVIEW.md](DEPLOYER-REVIEW.md) is the review; finding ids such as deploy-2 refer to it.

This file is public. Keep signer names, signer addresses and private arrangements out of it.

The commands are for zsh or bash on macOS. No command block contains a comment, so every line can be pasted as it is. Words in angle brackets, such as `<key>`, are values you fill in.

Hands-on time: about two and a half hours for steps 1 to 8 and about three hours for step 9, spread over two releases of 5chan and one of Seedit.

Every deploy, rehearsal and dry-run command below passes `DRY_RUN` explicitly and sets `DOTENV_CONFIG_PATH=/dev/null`, so nothing is read from a `.env` file. A `.env` holding `DRY_RUN=0` and an old key turns the dry-run command of the README into a live deploy (deploy-2). The checks of step 2 run in a clone that has no `.env`.

## What cannot be undone

| Action | Why it is final | What a mistake costs |
| --- | --- | --- |
| ETH sent to or from the deployer address (steps 4 and 8) | A transfer cannot be recalled. | ETH sent to a mistyped address is lost. Copy the address, and send a small amount first. |
| The deploy transaction (step 5) | The contract has no owner, no upgrade path and no setters. Name, symbol, plans, prices, price feed and staleness bound are fixed for good. | A new deployment at a new address, every consumer pointed at it (criteria manifest, challenge settings, apps), and passes already sold re-issued by hand. See "If a contract has to be replaced". |
| The first payout address | Only the current payout can hand the role on (`proposePayout`, then the new address calls `acceptPayout`). | A payout that cannot receive ETH makes every purchase revert until it hands the role on, and for good if it cannot call `proposePayout` either (money-1). A payout whose keys are lost keeps receiving proceeds nobody can move. |
| A payout handover, once the new address has called `acceptPayout` | Only the new payout can hand the role back. | Proceeds go wherever the new payout decides. |
| Every purchase | The contract never holds sale money and has no refund function. | Only the payout can send money back, by hand. |
| The address a pass is bought for | Passes cannot be transferred, re-keyed or revoked. | A pass on a lost key is lost (integration-5). |
| Merging a mainnet criteria manifest in `bitsocialnet/lists` | Released apps and the seeders read the manifest from `master` within the hour. The pubsub topic of each contest is the hash of its criteria, so new values mean new topics. | Votes on the old topics are not carried over. Every later change to a contest's criteria starts that contest from zero again. |
| Releasing an app with a contract address in it | Users on that release buy from that address until they update. | A wrong address in a release sells passes from the wrong contract. |

Everything else here can be repeated: dry runs, fork rehearsals, Etherscan verification, draft pull requests, seeder settings, and board settings, because step 9.7 saves a board's current challenge list before replacing it.

## 0. Decisions (made 2026-12-24)

The maintainer made these decisions on 2026-12-24, and decision 6 and the two conditions of the review at the end of this section on 2026-12-28. Decision 9 is open.

1. **Payout: one Safe for both passes, `0x442A54b2AFEe1db441Df5aA825059d663c96AA6E`.** It is the Safe that BSIP-13 names as the `.bso` fee recipient. Read from mainnet on 2026-12-22: it is a proxy of the canonical Safe 1.5.0 singleton and has executed 2 transactions. On 2026-12-24 it has 5 owners and a threshold of 4. The fork rehearsal of step 3 was run with it for both passes and the purchase was paid. With one Safe, the proceeds of the two passes are told apart only by each contract's `Purchased` events.
   - The deploy does not wait for the sixth key of the signer set that BSIP-13 describes. A key can be added at any time, and adding one does not change the Safe's address, so it does not affect the deployment. Until it is added, two unavailable keys leave 3, below the threshold: sales would continue, because a purchase only needs the Safe to accept ETH, but the proceeds could not be moved and the payout could not be handed on until a key came back.
2. **`maxStaleness` stays 7,200 s** (oracle-2, note A2 of the review, which would have widened it by a small margin and calls both choices defensible). It is fixed for good at deployment. `deploy/config.ts` already holds 7,200 s, so there is nothing to do. The prepared patch for 90,000 s is deleted from the repository; its last copy is `scripts/launch/max-staleness-25h.patch` at commit `2f4ed54`.
3. **No paid audit.** The contracts are deployed without a paid audit. If one ever has to change, a second version is deployed, the first is declared no longer supported, and the communities move to the new one. Section 6 of the review recommends deploying on schedule under six conditions. This runbook covers the first (steps 1 and 2: what is deployed is the pinned build) and the fourth (a replacement plan, "If a contract has to be replaced" below). The third, a link from the README to the review, is part of mintpass 48. The second, Slither and Aderyn, was met on 2026-12-24: see below. The fifth is not settled, and the fourth lacks a name: see "Still open" below.
4. **The permanent properties are accepted.** Group B of section 2 and all of section 3 of the review list what can never be revisited: no image in the token metadata, fixed prices, no pause, no revocation, sales that end for good if the price feed is retired.

Four more do not block the deploy. Each concerns one later step:

5. **5chan's pass login is a Token and PIN** (step 9.2). `bitsocialnet/5chan` 1381 replaces the login by an outside wallet's signature on `#/pass/auth` with a Token and PIN, and the wallet login is not kept beside it: a pass then needs no wallet to use, and it sits on a fresh address instead of the buyer's main wallet. Until a pass is on sale that page says there is none to log in with, which is why step 1.2 holds 1381 back until the pass is sold.
   - Added on 2026-12-26: when a paid Token and PIN is confirmed while the device is logged in with another, the paid one replaces it. The paid ones were made on the device and nobody has typed them in; the ones they replace were typed in by whoever holds them. 1381 does this at `79ae36091`, and a test pins it.
   - Added on 2026-12-27, two decisions. A login must not store over a paid Token and PIN: a login that was already submitted when the device got other ones is refused and says so. And the rule of 2026-12-26 also holds for a pass found later: when the device finds the Token and PIN it made for a payment holding a pass, on a later load of the pass page or on a click on Buy, they replace a login with another Token and PIN, and the page says so. 1381 does both at `e90e0379e`; what is left is in [launch-status.md](launch-status.md), "Nearby problems", 5chan.
6. **On 5chan the most voted board opens the directory** (before step 9.5; decided on 2026-12-28). Not only the directory page: `/x/`, the home page and every board link open the board with the most votes. There is no minimum, so one vote is enough until others outvote it, and a submitted board can win. Until somebody votes, the published list decides, manual scores included. The board must be online and meet the directory's requirements, as before. `bitsocialnet/5chan` 1389 does this; test votes never count, so it changes nothing before step 9.5.
7. **On Seedit the most voted community opens the short link** (step 9.8; decided on 2026-12-28). With the mainnet manifest a directory page orders communities by votes, and `/s/<code>` opens the most voted one. One confirmed vote is enough, and a submitted community can win without meeting the hosting requirements of a listed one. Until somebody votes, the published list decides. Subscriptions, defaults and winner-change notices keep following the published list. `bitsocialnet/seedit` 961, merged on 2026-12-28, does this.
8. **Seedit accounts on the older built-in wallet cannot buy Gold at the launch; accepted.** `bitsocialnet/seedit` 952 takes no payment from them: restoring such an account on another device gives it another address, and Gold cannot be moved. They read a notice instead of the purchase form. Which of the three ways to serve them follows is not chosen; they are in that pull request's description, with their costs.

9. **Open: posting with a pass instead of the spam blocker** (step 9.7). A board that accepts the pass this way no longer asks the spam blocker about a holder, so a holder can also post through Tor. One pass can back any number of author keys (integration-3), and a ban applies to an author key, so a banned holder can post again with a new key. Hold step 9.7 until a ban follows the pass, or accept this first.

Met on 2026-12-24: **Slither and Aderyn** on the deploy build, the second condition of section 6 of the review. The deploy commit does not exist until pull requests 45, 46 and 48 are merged; the tools ran on the build that merging them gives, and step 2, items 3 and 4, confirm that the deploy clone is that build. Slither 0.11.6 reported 75 results and Aderyn 0.6.8 reported 24. Each was read twice, and none was judged a defect of the contract: 20 are false positives and 79 are by design, style notes, or in code that is not deployed. [STATIC-ANALYSIS.md](STATIC-ANALYSIS.md) has every result with its verdict, and what was installed. Step 2, item 6 says what ties the deploy clone to that run.

Settled on 2026-12-28, the last two conditions of section 6 of the review:

- **No human review.** The short independent review of the fifth condition is waived, like the paid audit of decision 3. The contract was scanned twice with AuditAgent, an automated tool, the second time on 2026-12-28 at `38181a4`, whose `contracts/MintPass.sol` is the one on `master`. The second scan reported no high or medium finding and one low: purchases stop for good if the price feed is retired. That is oracle-1, accepted in decision 4.
- **The two maintainers decide when to start a replacement.** They also control the payout Safe. "If a contract has to be replaced" below says how.

## 1. Merge before deploying (15 minutes)

1. Done on 2026-12-28: the pull request that adds `sinceOf` to the contract (mintpass 45), the test workflow (mintpass 46), and the review, the Foundry suite and this file (mintpass 48). The contract on `master` before 45 is a different contract and was not reviewed (deploy-1).
2. Of the app pull requests, `bitsocialnet/seedit` 952 was merged on 2026-12-28: it ships with no contract address, so nothing is on sale. Do not merge `bitsocialnet/5chan` 1381 yet. Step 9.2 merges the address into it first, and it changes the pass login (decision 5).

## 2. Pre-flight in a clean clone (25 minutes)

A clean clone has no `.env`, no old deployment records and no uncommitted source. Both mainnet deployments must come from this one clone: the script's refusal to deploy a pass twice only sees the records in its own checkout (deploy-4). Foundry must be installed (`forge --version`; the review used 1.10.1).

```sh
git clone https://github.com/bitsocialnet/mintpass.git ~/mintpass-deploy
cd ~/mintpass-deploy
git log -1 --format='%H %s'
git status --short
ls .env deployments
corepack enable
yarn install --immutable
yarn test
yarn typecheck
yarn coverage
yarn test:fork
yarn test:fuzz
yarn hardhat compile --force
forge build --force
yarn check:bytecode
node -e 'const {ethers}=require("ethers");const a=require("./artifacts/contracts/MintPass.sol/MintPass.json");console.log((a.deployedBytecode.length-2)/2,(a.bytecode.length-2)/2,ethers.keccak256(a.bytecode))'
shasum -a 256 contracts/MintPass.sol hardhat.config.ts deploy/config.ts
```

`yarn test:fork` uses `MAINNET_RPC_URL` if it is set and a public endpoint otherwise.

Expected:

1. `git status --short` prints nothing, and `ls` reports that neither `.env` nor `deployments` exists.
2. Every test command exits 0: `yarn test` reports 91 passing and 5 pending, `yarn coverage` 100% for `MintPass.sol`, `yarn test:fork` 5 passing, `yarn test:fuzz` 77 tests passed and 0 failed. `yarn check:bytecode` prints `code identical` twice. `yarn coverage` leaves instrumented artifacts behind, which is why the forced compile comes before the `node` line.
3. The `node` line prints `9787 11618 0x1b7253d8fca67ea602291d74464959b477bf41ab015756da763bf68ae29a1ee7`: the sizes of the deployed and creation bytecode and the hash of the creation bytecode. This hash covers `MintPass.sol` and every source it imports, byte for byte, comments included, and the compiler settings. It does not cover the four test doubles in `contracts/test/`, which are compiled but never deployed. It is what ties the build to the reviewed contract.
4. The first two checksums are

   ```text
   2fdb0800bcfbf08dff534f298ae1e6ff7c18dd4d51f8d9867137b66ab9d589e8  contracts/MintPass.sol
   8444692c3796acbccc409f78e990ceff6bee0aac1fc3b03bec4552ba533354a2  hardhat.config.ts
   ```

   and the third is `57b26ac4c7797ece00347c223ea235aedeeccd5cc0ebd163292f43c93acb525c  deploy/config.ts`. That file holds `maxStaleness` 7,200 s (decision 2).

If the `node` line or a checksum differs, the contract or its build changed after the review. Stop and find out why. Write down the commit hash that `git log` printed.

5. Set the values used below. Use a mainnet RPC endpoint you trust. `SAFE` is the payout of both passes (step 0, decision 1). Copy the address from the block below and do not retype it. Every command passes `PAYOUT_ADDRESS=$SAFE` to the script, so what `echo $SAFE` prints is what gets deployed.

   ```sh
   export MAINNET_RPC_URL=<your mainnet RPC URL>
   export SAFE=0x442A54b2AFEe1db441Df5aA825059d663c96AA6E
   echo $SAFE
   ```

   Prove the payout on mainnet by hand. The script accepts any address, including one with no code and a mistyped one written in lowercase (money-2):

   ```sh
   cast code $SAFE --rpc-url $MAINNET_RPC_URL | cut -c1-12
   cast call $SAFE 'VERSION()(string)' --rpc-url $MAINNET_RPC_URL
   cast call $SAFE 'getThreshold()(uint256)' --rpc-url $MAINNET_RPC_URL
   cast call $SAFE 'getOwners()(address[])' --rpc-url $MAINNET_RPC_URL
   ```

   Expected: code that is not `0x`; the Safe version (`"1.5.0"`); the threshold you expect (`4`); and exactly the owner addresses the signers hold. Before deploy day, have each signer confirm their own address in that list.
6. Slither and Aderyn need no run here. They were run on 2026-12-24 on this build, the second condition of section 6 of the review, and no result was judged a defect ([STATIC-ANALYSIS.md](STATIC-ANALYSIS.md)). Items 3 and 4 tie this clone to that run: the hash of the creation bytecode and the checksum of `contracts/MintPass.sol` are those of the build that was analysed. If either differed you have already stopped, and a changed contract needs both tools run again before it is deployed.

## 3. Rehearse on a local fork (5 minutes)

This deploys to a copy of mainnet inside the Hardhat process, runs the post-deploy checks and buys one pass. Nothing is sent to a live chain and no key is needed. `DRY_RUN=0` is correct here: `deploy:fork` only ever talks to the local copy.

```sh
env -u DEPLOYER_PRIVATE_KEY DOTENV_CONFIG_PATH=/dev/null FORK_URL=$MAINNET_RPC_URL DEPLOYMENT=5chan-pass PAYOUT_ADDRESS=$SAFE DRY_RUN=0 yarn deploy:fork
env -u DEPLOYER_PRIVATE_KEY DOTENV_CONFIG_PATH=/dev/null FORK_URL=$MAINNET_RPC_URL DEPLOYMENT=seedit-gold PAYOUT_ADDRESS=$SAFE DRY_RUN=0 yarn deploy:fork
rm -r deployments
```

Expected for each: `mode            LIVE` (it does send, but only to the local copy), `network         hardhat (local, mainnet parameters) chainId 31337`, an `init code hash` line, eight `check ... ok` lines and a last line `smoke purchase ... balanceOf(holder) = 1`. The smoke purchase shows that this address accepts the ETH a purchase sends. If it reverts, do not deploy with that payout. The two init code hashes must be the ones in the table of step 4. Another hash here means a wrong payout or a changed build: stop before funding the deployer. The `rm` removes the local records the rehearsal wrote (`*-hardhat.*`, ignored by git).

## 4. Deployer key and dry run (15 minutes)

1. Create a fresh address used for nothing else. Keep its key out of files and shell history. One way: open a new terminal window, run `cast wallet new`, copy the private key into a password manager, and close that window.
2. Send it ETH for two deployments. A deployment uses about 2.37M gas, about 0.002 ETH at the fee of 2026-12-22; the dry run below prints the cost at the current fee. Fund at least three times that for each pass. On an underfunded deployer the script only prints a warning, then writes the record and sends anyway, which leaves a `broadcasting` record to clean up (deploy-5). This transfer is the first real transaction of the launch.
3. Load the key into the terminal of step 2 only. `read -s` does not echo and writes nothing to history:

   ```sh
   read -rs DEPLOYER_PRIVATE_KEY && export DEPLOYER_PRIVATE_KEY
   ```

   From here until step 8 this terminal holds the key. Use it for the commands of steps 4 to 6 and nothing else. The app builds of step 7 run in another terminal that never held it.
4. Dry run both passes against mainnet. Nothing is sent.

   ```sh
   DOTENV_CONFIG_PATH=/dev/null DEPLOYMENT=5chan-pass PAYOUT_ADDRESS=$SAFE DRY_RUN=1 yarn deploy --network mainnet
   DOTENV_CONFIG_PATH=/dev/null DEPLOYMENT=seedit-gold PAYOUT_ADDRESS=$SAFE DRY_RUN=1 yarn deploy --network mainnet
   ```

   Read every line. Expected:

   | Line | 5chan-pass | seedit-gold |
   | --- | --- | --- |
   | `mode` | `DRY RUN (nothing will be sent)` | same |
   | `network` | `mainnet chainId 1` | same |
   | `deployment` | `5chan-pass: "5chan Pass" (5PASS)` | `seedit-gold: "Seedit Gold" (SGOLD)` |
   | `payout` | the Safe, followed by `(a contract: it must accept plain ETH transfers)` | same |
   | `price feed` | `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419 "ETH / USD", 8 decimals` | same |
   | `feed answer` | the current ETH price, an age under an hour or so, `max 7200s`, and no `WARNING` line | same |
   | `plan 0` | `365 days for $30.00 = ... ETH now` | same |
   | `plan 1` | `1095 days for $60.00 = ... ETH now`, twice plan 0 | same |
   | `deployer` | your fresh address | same |
   | `deploy gas` | about 2,365,000 | about 2,365,000 |
   | `init code hash` | `0xe2d916b857c1930b4625d5ea82b6a6b002c210f8de3aa0e8b9c7c0c1ce09e844` | `0x7e00f57054d504456cb41938fd2fe5380811104400b4634d48092eda4429c9ab` |

   The init code hash is the hash of the exact bytes the deploy transaction will carry: the compiled contract and the constructor values. The hashes above hold for the build of step 2 with the Safe of step 0 as payout and `maxStaleness` 7,200 s. They were computed again on 2026-12-24 from the compiled contract and these values, without the deploy script (row M17 of the status table). The fork rehearsal, the dry run and the live run must all print them. Any other hash means that the payout, another constructor value or the build differs: stop. If the `payout` line does not say `a contract`, the address has no code on mainnet: stop (money-2).

## 5. Deploy (5 minutes each). Irreversible.

Pick a time when fees are low. Deploy `5chan-pass`, do steps 6 and 7 for it, then come back here for `seedit-gold`. The variable `D` names the pass in every command of steps 5 and 6. For the first pass:

```sh
export D=5chan-pass
```

`echo $SAFE` must print `0x442A54b2AFEe1db441Df5aA825059d663c96AA6E`. The script sends without asking.

The deploy command, the same for both passes:

```sh
DOTENV_CONFIG_PATH=/dev/null DEPLOYMENT=$D PAYOUT_ADDRESS=$SAFE DRY_RUN=0 yarn deploy --network mainnet
```

Expected: `mode            LIVE`, `network         mainnet chainId 1`, the same values and the same init code hash as the dry run, and no `WARNING` line about the deployer balance. Then `record          deployments/5chan-pass-mainnet.json (before sending: address 0x..., nonce 0)` and `tx              0x...`, and after two confirmations `address`, `gas used`, `saved`, eight `check ... ok` lines, a `verify:` command and an `explorer:` link.

```sh
PASS=$(jq -er 'select(.status == "deployed").address' deployments/$D-mainnet.json) && export PASS
TX=$(jq -er .txHash deployments/$D-mainnet.json) && export TX
echo $PASS $TX
mkdir -p ~/mintpass-deploy-records && cp deployments/$D-mainnet.* ~/mintpass-deploy-records/
```

The `echo` must print the address and transaction hash the script printed. If either is empty or `null`, stop. For the second pass the address must differ from the first. The copy keeps the record if the clone is lost. Do not switch branches in this clone until both passes are deployed: the build must stay the one checked in step 2.

**If the run stops after the record was written** (network error, closed terminal), do not delete the record and do not deploy again blindly: the transaction may still land. In a new terminal, `cd ~/mintpass-deploy` first and set `MAINNET_RPC_URL`, `SAFE`, `D` and the key again. Run the deploy command once more and follow the message it prints; "Recovering an interrupted deploy" in the README explains its three cases. In the first case, where the nonce is used and the address holds this pass with every recorded value, the transaction did land, but the record still says `broadcasting` and has no transaction hash, so the commands above print nothing. Complete it by hand. The transaction hash is the `tx` line of the interrupted run, or the deployer's transaction with the record's `nonce` on Etherscan:

```sh
F=deployments/$D-mainnet.json
TX=<transaction hash>
B=$(cast receipt $TX blockNumber --rpc-url $MAINNET_RPC_URL)
jq --arg tx "$TX" --argjson b "$B" '.status="deployed"|.txHash=$tx|.blockNumber=$b' $F > $F.new && mv $F.new $F
```

Then run the four lines above again. The record only shows that a contract with these constructor values is at the address; step 6.1 is what proves that the transaction carried the reviewed bytes, so do not skip it for a recovered deployment.

## 6. Check what is on chain (10 minutes each)

1. The transaction carried the bytes that were reviewed:

   ```sh
   cast keccak "$(cast tx $TX input --rpc-url $MAINNET_RPC_URL)"
   ```

   Expected: the init code hash of step 4 for this pass.

2. The contract reports the intended values:

   ```sh
   cast call $PASS 'name()(string)' --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'symbol()(string)' --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'payout()(address)' --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'pendingPayout()(address)' --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'priceFeed()(address)' --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'maxStaleness()(uint256)' --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'plans()((uint64,uint128)[])' --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'supportsInterface(bytes4)(bool)' 0xb45a3c0e --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'sinceOf(address)(uint256)' $SAFE --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'quote(uint256)(uint256)' 0 --rpc-url $MAINNET_RPC_URL
   cast call $PASS 'quote(uint256)(uint256)' 1 --rpc-url $MAINNET_RPC_URL
   ```

   Expected, in order: `"5chan Pass"`, `"5PASS"`, the Safe, the zero address, `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`, `7200`, `[(31536000 [3.153e7], 3000), (94608000 [9.46e7], 6000)]`, `true`, `0`, and the prices of the two plans in wei ($30 and $60 at the current feed price, the second exactly twice the first or one wei off). `cast` adds a rounded form in square brackets after numbers of 10,000 and above, for example `31536000 [3.153e7]`.

   `sinceOf` answering `0` instead of reverting shows this is the build with `sinceOf` (deploy-1). The two `quote` calls are the only check that makes the new contract read the price feed (oracle-4).

3. Verify the source on Etherscan. This needs an Etherscan API key and has never been run from this repository against the real API (deploy-12), so try the key first on the Sepolia rehearsal pass if you still have its record, in the checkout that holds it: `DOTENV_CONFIG_PATH=/dev/null ETHERSCAN_API_KEY=<key> yarn hardhat verify --network sepolia --constructor-args <its .args.js file> <its address>`. That sends no transaction.

   ```sh
   DOTENV_CONFIG_PATH=/dev/null ETHERSCAN_API_KEY=<key> yarn hardhat verify --network mainnet --constructor-args deployments/$D-mainnet.args.js $PASS
   ```

   Expected: `Successfully verified contract MintPass on the block explorer`. For the second pass the plugin may answer that the contract is already verified, because the bytecode is the same; then check on its Etherscan page that the constructor arguments shown are those of Seedit Gold. Verification can be repeated and does not change the contract.

   If the plugin fails, verify by hand on etherscan.io. Prepare the two inputs:

   ```sh
   jq .input artifacts/build-info/*.json > ~/mintpass-standard-input.json
   cast abi-encode 'constructor(string,string,address,address,uint256,(uint64,uint128)[])' "5chan Pass" 5PASS $SAFE 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419 7200 '[(31536000,3000),(94608000,6000)]'
   ```

   Upload the file as "Solidity (Standard-Json-Input)" with compiler `v0.8.30+commit.73712a01`, and paste the output of the second command, without its leading `0x`, as the constructor arguments. Use `"Seedit Gold" SGOLD` for the second pass.

## 7. Buy one real pass (20 minutes each). Real money.

Do this in a second terminal that never held the deployer key. Copy the address from the first terminal (`echo $PASS`) and set it there together with the RPC URL and the payout Safe:

```sh
export PASS=<address printed in step 5>
export MAINNET_RPC_URL=<your mainnet RPC URL>
export SAFE=0x442A54b2AFEe1db441Df5aA825059d663c96AA6E
```

Neither purchase page has an address yet, so a build sells nothing until it is given one. Start a local build of the app with the new address. 5chan's page is on the branch of 1381; Seedit's is on `master` since 952 was merged.

For the 5chan Pass:

```sh
gh repo clone bitsocialnet/5chan ~/5chan-launch
cd ~/5chan-launch
gh pr checkout 1381
corepack yarn install --immutable
VITE_PASS_DEPLOYMENT=1:$PASS corepack yarn start
```

Open the address the command prints and go to `#/pass`.

For Seedit Gold, on the Node version its `.nvmrc` pins (`nvm install` in the clone installs and selects it):

```sh
gh repo clone bitsocialnet/seedit ~/seedit-launch
cd ~/seedit-launch
corepack yarn install --immutable
VITE_GOLD_DEPLOYMENT=1:$PASS corepack yarn start
```

Open the address the command prints and go to `#/gold`.

The Gold page asks for an account first. Click "sign up", type a display name and choose "Continue without email", or click "Log in" and "Import account key" to use a key you have. Signing up with an email needs the account service at `rpc.bitsocialforge.com`, which was not open to the public on 2026-12-30.

Buy plan 0 with a browser wallet on Ethereum mainnet. This is the first run of either purchase page against a real wallet extension and a public chain: until now they ran against a local chain with a stand-in wallet.

- Neither page lets you choose the address the pass is issued to. 5chan issues it to a wallet derived from a Token and PIN it creates in that browser and never shows the address: copy the Token and PIN into your password manager before you confirm in the wallet. Seedit issues it to the account's built-in wallet and shows the address: download the account key in the settings first. Without them a pass that was really paid for is lost when the browser's data is cleared, and you need this pass again in steps 9.5 and 9.7 (5chan) or 9.8 (Seedit).
- The wallet asks for the price of `quote(0)` from step 6 plus a 2% buffer. The contract keeps the quote for the payout and returns the rest in the same transaction.

When the page shows the payment as confirmed, copy the transaction hash from the wallet and check the chain in a third terminal, with `PASS`, `MAINNET_RPC_URL` and `SAFE` set as above:

```sh
HOLDER=$(cast call $PASS 'ownerOf(uint256)(address)' 1 --rpc-url $MAINNET_RPC_URL) && export HOLDER
BUY=<purchase transaction hash>
B=$(cast receipt $BUY blockNumber --rpc-url $MAINNET_RPC_URL)
cast block $B -f timestamp --rpc-url $MAINNET_RPC_URL
cast logs --address $PASS --from-block $B --to-block $B --rpc-url $MAINNET_RPC_URL 'Purchased(address indexed payer,address indexed to,uint256 indexed tokenId,uint256 planId,uint256 paidWei,uint256 expiresAt)'
cast call $PASS 'balanceOf(address)(uint256)' $HOLDER --rpc-url $MAINNET_RPC_URL
cast call $PASS 'tokenOf(address)(uint256)' $HOLDER --rpc-url $MAINNET_RPC_URL
cast call $PASS 'expiresAt(uint256)(uint256)' 1 --rpc-url $MAINNET_RPC_URL
cast call $PASS 'sinceOf(address)(uint256)' $HOLDER --rpc-url $MAINNET_RPC_URL
cast balance $SAFE --block $((B - 1)) --rpc-url $MAINNET_RPC_URL
cast balance $SAFE --block $B --rpc-url $MAINNET_RPC_URL
cast balance $PASS --rpc-url $MAINNET_RPC_URL
```

Expected, in order: the block's timestamp; one log whose `decoded` part shows your wallet as `payer`, `$HOLDER` as `to`, `tokenId: 1`, `planId: 0`, `paidWei` equal to `quote(0)` at that block, and `expiresAt`; then `1`; `1`; the same `expiresAt`, which is the block's timestamp plus 31,536,000; the block's timestamp; two Safe balances that differ by exactly `paidWei`; and `0` for the contract's own balance. Token 1 is the first pass sold, so `ownerOf(1)` is the address your pass was issued to. Run these soon after the purchase: some endpoints refuse balances at blocks more than a few minutes old. Announce nothing before this step has passed.

Then go back to the first terminal and repeat steps 5 to 7 for the second pass. Set

```sh
export D=seedit-gold
```

and continue with the deploy command of step 5. Do not run `export D=5chan-pass` again. Expected differences: name `"Seedit Gold"`, symbol `"SGOLD"`, record `deployments/seedit-gold-mainnet.json`, deployer nonce 1, a different address from the first pass, and in 6.1 the seedit-gold init code hash.

## 8. Record the deployments (15 minutes)

In the first terminal:

```sh
unset DEPLOYER_PRIVATE_KEY
```

The draft pull request "docs: record the mainnet deployments" (mintpass 47) already holds the README table and the mintpass.org addresses as placeholders. Check it out in the deploy clone, where the four record files already are:

```sh
gh pr checkout 47
ls deployments
```

Then run the commands under "After both deployments" in its description: they substitute the two addresses from the records, check that no placeholder is left, commit and push. Mark the pull request ready and merge it. After the merge, put the clone back on `master`, which has the script step 9 uses:

```sh
git switch master
git pull --ff-only
ls scripts/launch/derive-criteria.mjs deployments
```

Then move the ETH left in the deployer address out: import the key from your password manager into a wallet app, send the balance to an address you copy, and check the transfer on Etherscan before you delete the key. The deployer has no rights over the contracts.

## 9. Point everything at the new addresses

Nothing in this step sends a transaction: the real purchases were step 7, and the vote of 9.5 is a signed message that costs nothing. 9.2, 9.3, 9.5, 9.6 and 9.8 finish pull requests that already exist, the mainnet ones as drafts with the zero address as a placeholder. 9.4 and 9.7 are settings on your own hosts. The merges marked **live switch** change what released apps do within the hour, and a board edit in 9.7 applies to that board at once.

Merging to `master` does not publish either app. The release workflow of each repository publishes the site and the apps when a `v*` tag is pushed; "release" below means cutting a release the way that repository's `release` skill describes and waiting for the workflow:

```sh
gh run list --repo bitsocialnet/5chan --workflow release.yml --limit 1
```

For Seedit the same with `--repo bitsocialnet/seedit`.

The pull request numbers are those open on 2026-12-23. [launch-status.md](launch-status.md) lists them with their state.

### 9.1 Set the two addresses (2 minutes, in every new terminal)

```sh
PASS5=$(jq -er 'select(.status == "deployed").address' ~/mintpass-deploy-records/5chan-pass-mainnet.json) && export PASS5
GOLD=$(jq -er 'select(.status == "deployed").address' ~/mintpass-deploy-records/seedit-gold-mainnet.json) && export GOLD
export MINTPASS=~/mintpass-deploy
echo ${#PASS5} ${#GOLD} $PASS5 $GOLD
ls $MINTPASS/scripts/launch/derive-criteria.mjs
```

Expected: `42 42` and the two different addresses of step 5, then the path of the script. Any other length means a record is missing or not completed: stop, because several commands below would write an empty address without failing.

### 9.2 5chan sells the pass (20 minutes, then a release)

Draft `bitsocialnet/5chan` 1382 sits on top of the purchase pull request 1381. It sets the default address, and moves the directory votes to mainnet RPC endpoints that serve state 30 days old.

```sh
cd ~/5chan-launch
gh pr checkout 1382
sed -i '' "s/0x0000000000000000000000000000000000000000/$PASS5/" src/lib/pass-deployment-id.ts
grep -c 0x0000000000000000000000000000000000000000 src/lib/pass-deployment-id.ts
grep -c "1:$PASS5" src/lib/pass-deployment-id.ts
corepack yarn exec vitest run src/lib/__tests__/pass-deployment-id.test.ts
git commit -m "feat(pass): set the address of the 5chan Pass on Ethereum mainnet" src/lib/pass-deployment-id.ts
git push
gh pr ready 1382
```

Expected: the first count is `0`, the second `1`, and the test file passes. That test fails on purpose while the placeholder is in the file, so 1382 cannot go green by accident.

1382 also needs its own size ceilings, because the startup size check fails without them and the draft does not run that check itself. Skip this block if `maxRawBytes` on the branch is 2114512 already:

```sh
sed -i '' -e 's/"maxRawBytes": 2113102,/"maxRawBytes": 2114512,/' -e 's/"maxHomeRawBytes": 1369979,/"maxHomeRawBytes": 1371343,/' scripts/load-perf/startup-bytes-budget.json
corepack yarn install --immutable
corepack yarn build
corepack yarn perf:startup-bytes
git checkout src/data
git commit -m "chore(perf): set the startup ceilings to the measured build with the pass on sale" scripts/load-perf/startup-bytes-budget.json
git push
```

Expected: the size check prints `board: app code within the 2114512-byte ceiling` and `home: app code within the 1371343-byte ceiling`, and exits 0. If it prints `grew to`, the code has changed since 2026-12-28: put the numbers it prints into the file, with the reason in `ceilingReason`. The `git checkout` drops the voting manifest the build downloads. 1383 needs no ceilings of its own: it measures 395 bytes more than these on a board and 362 on home, which the allowance of 1,024 covers.

Merge 1382 into the purchase branch, wait for the full checks on 1381 (they only run for pull requests into `master`), then merge 1381 with a merge commit, not a squash (9.6 needs that):

```sh
gh pr checks 1381 --repo bitsocialnet/5chan --watch && gh pr merge 1381 --repo bitsocialnet/5chan --merge
```

If 1381 was merged earlier, point 1382 at `master` instead and merge it there: `gh pr edit 1382 --repo bitsocialnet/5chan --base master`. After a squash merge of 1381, 1382 then conflicts with `master`. On the 1382 branch:

```sh
git fetch origin pull/1381/head
git merge-base --is-ancestor FETCH_HEAD HEAD && echo contained || git merge --no-edit FETCH_HEAD
SQUASH=$(gh pr view 1381 --repo bitsocialnet/5chan --json mergeCommit --jq .mergeCommit.oid)
git fetch origin
git merge --no-edit $SQUASH~1
git merge --no-edit -s ours $SQUASH
git merge --no-edit origin/master
git diff --stat origin/master HEAD
```

Expected: the `merge-base` line prints `contained`. If 1382 lacks the last commits of 1381, that line merges them instead, because the merge with `-s ours` further down would drop them without a word; should that merge stop on a conflict, resolve it before going on. The merge with `-s ours` records the squash commit as merged and keeps this branch's files, which already contain all of 1381. Do not use `git merge -X ours origin/master` here: in the rehearsal it brought the on-sale/off-sale switch and an old test back into `src/views/faq/` without reporting a conflict.

The `diff --stat` must list 46 files: the 35 locale files, `src/lib/pass-deployment-id.ts`, `src/lib/pubsub-voter.ts`, `src/views/pass/pass.tsx`, `src/views/pass/pass.module.css`, `src/views/pass-auth/pass-auth.tsx`, `src/views/faq/faq.tsx`, four test files (of the deployment id and of those three pages) and `scripts/load-perf/startup-bytes-budget.json`. 1382 also deletes the texts of the site without a pass on sale, which is why it touches the locale files. Push only when the list matches:

```sh
git push
```

Release 5chan. Once 1382 is merged, a blank `VITE_PASS_DEPLOYMENT` no longer takes the pass off sale; the way back is to revert that merge and release again. That revert takes the pass contract out of the app, not only the sale: `#/pass/auth` then says there is no pass to log in with, so a holder can no longer log in with a Token and PIN on a new device or after logging out, and cannot vote there. A device that is already logged in keeps signing votes with its stored Token and PIN (read in the code, not run). After 9.5 use the revert only if that is acceptable; it is the login of step 0, decision 5. The production build must not set `VITE_PASS_DEPLOYMENT`: it overrides the default, and no test catches that. So check the published app: open `https://5chan.app/#/pass`, see both plans with prices, press Pay, compare the contract address the wallet shows with `$PASS5`, and reject.

Released this way, 5chan sells passes but votes still count the test pass. The pass page already says the pass is for directory voting, so do 9.3 to 9.5 the same day.

### 9.3 Put the pass address in the 5chan voting manifest (10 minutes). Do not merge yet.

Draft `bitsocialnet/lists` 16 is the mainnet criteria manifest for 5chan.

```sh
gh repo clone bitsocialnet/lists ~/lists-launch
cd ~/lists-launch
gh pr checkout 16
sed -i '' "s/0x0000000000000000000000000000000000000000/$PASS5/g" 5chan-directory-criteria.jsonc README.md
grep -c 0x0000000000000000000000000000000000000000 5chan-directory-criteria.jsonc README.md
node $MINTPASS/scripts/launch/derive-criteria.mjs ~/5chan-launch/node_modules/@bitsocial/pubsub-voting/dist/index.js 5chan-directory-criteria.jsonc '^5chan-dir-(.+)-vote-\d+$' $PASS5
git commit -am "chore: gate the 5chan directory contests with the mainnet 5chan Pass"
git push
git rev-parse HEAD
```

Expected: both counts are `0`; the script prints 65 contests, 65 unique ids, chain `1`, `300`, `720`, one gate, `"gateIsExpectedContract": true`, and exits 0. Note the commit hash the last line prints: 9.4 uses it.

### 9.4 Seeders join the new contests (10 minutes a host, then wait)

Browsers cannot reach each other directly, so a contest nobody seeds shows an empty tally. On every `bitsocial-seeder`, before 9.5:

- Run v0.10.18 or later.
- Give it mainnet endpoints that serve state 216,300 blocks behind the head (720 buckets of 300 blocks, plus one bucket). The setting is a JSON map with one key per chain, so add the key `1` to the value the host has today. With the README's sample value that is:

  ```sh
  VOTES_CHAIN_RPC_URLS='{"84532":["https://sepolia.base.org"],"1":["https://mainnet.gateway.tenderly.co","https://eth-mainnet.public.blastapi.io","https://rpc.mevblocker.io"]}'
  ```

  These three served that state on 2026-12-22. Add your own archive endpoint if you have one; the seeder asks all of them at once, so the order does not matter. Its health check only reads the chain head, so an endpoint that refuses old state still looks healthy.
- Seed the new contests ahead of the merge. Setting `VOTES_MANIFEST_SOURCES` replaces the default, so it must name the live file and the pushed one:

  ```sh
  VOTES_MANIFEST_SOURCES=https://raw.githubusercontent.com/bitsocialnet/lists/master/5chan-directory-criteria.jsonc,https://raw.githubusercontent.com/bitsocialnet/lists/<commit of 9.3>/5chan-directory-criteria.jsonc
  ```

  Restart the seeder and wait for one `joined` line for each of the 65 contests whose id ends in `-vote-1`. A line `failed loading votes manifest source ... got status 404` means the URL or the commit hash is wrong; the seeder keeps running on the other source and tries again every 10 minutes. After 9.5, when browsers show mainnet tallies, remove the second entry.

### 9.5 Directory votes count the mainnet pass (10 minutes, then up to an hour for clients). Live switch.

Released 5chan apps read the manifest from `master` and cache it for an hour, and seeders read it again every 10 minutes. Merging `bitsocialnet/lists` 16 moves them all to new contests on mainnet with no app release. Votes on the test contests are not carried over.

Merge only when all of this is true:

- step 7 passed for the 5chan Pass, and a 5chan release that sells it is out (9.2). Otherwise voters are told they need a pass they cannot buy;
- the seeders have joined the new contests (9.4);
- the public mainnet endpoints still serve state 216,300 blocks back today: run the command of row V4 in [launch-status.md](launch-status.md) again. It reads `$RPC` and `$SAFE`, which step 9.1 does not set: in a new terminal run `export RPC=<your mainnet RPC URL>` and `export SAFE=0x442A54b2AFEe1db441Df5aA825059d663c96AA6E` first. The apps' vote endpoints and the seeders' sample value come from that list, and an endpoint that now refuses old state makes votes fail to verify for whoever asks it;
- every other copy of the manifest has the same values: the generator script the manifest's description names is not in the `lists` repository, and a separate voting site may hold its own copy. One differing character gives different topics with no error on either side;
- a 5chan release that contains `bitsocialnet/5chan` 1389 is out (step 0, decision 6). Without it the directory page follows the votes while `/x/` and the home page keep following the published list.

Then mark 16 ready and merge it. Check what clients now read, and cast the first real vote:

```sh
curl -s https://raw.githubusercontent.com/bitsocialnet/lists/master/5chan-directory-criteria.jsonc | grep -c $PASS5
```

Expected: `1`. GitHub can serve the old file for a few minutes; repeat until it does. An hour later, log in to the released app on `#/pass/auth` with the Token and PIN of step 7, vote on one directory page, and see from a second browser that the vote is counted. No vote has been cast on a mainnet contest before this one.

### 9.6 5chan bundles the same manifest (15 minutes, then a release)

Draft `bitsocialnet/5chan` 1383 updates the copy of the manifest that 5chan ships and the contest ids its tests pin. It can only be finished after 9.5, because the 5chan build copies the manifest from `lists` `master`.

```sh
cd ~/5chan-launch
gh pr checkout 1383
git fetch origin
git merge --no-edit origin/master
git diff --stat origin/master HEAD
sed -i '' "s/0x0000000000000000000000000000000000000000/$PASS5/" src/data/5chan-directory-criteria.jsonc
git commit -m "chore(directory-vote): set the pass address in the bundled voting manifest" src/data/5chan-directory-criteria.jsonc
corepack yarn sync:directories
```

Expected: the merge has no conflicts. If it has some, 1381 was squashed: resolve them by hand and do not use `-X theirs`, which puts the old answer about who controls the directories back into `src/views/faq/faq.tsx` without reporting it. The `diff --stat` lists only the manifest, the translation files, `src/views/faq/faq.tsx`, `src/lib/directory-vote-contest-id.ts`, `README.md`, `public/llms-full.txt` and five test files; `sync:directories` prints `Vendored vote criteria already up to date (65 contests)`. If it prints `Mirrored vote criteria` instead, GitHub still serves the old file or the address differs: run `git checkout src/data/5chan-directory-criteria.jsonc`, wait five minutes and run it again. A failed download only prints a warning, so look for the line. Then, as one line, so that nothing is pushed if a check fails:

```sh
git diff --exit-code src/data/5chan-directory-criteria.jsonc && corepack yarn exec vitest run && gh pr edit 1383 --base master && git push && gh pr ready 1383
```

`git diff --exit-code` succeeding shows the bundled copy is byte-identical to the merged one; the suite includes a test that fails if the pass on sale and the pass that gates votes differ. Merge 1383 when its checks pass, and release.

### 9.7 Captcha-free posting for holders (15 minutes for the first board)

The README section "5chan Pass and Seedit Gold" of `bitsocialnet/evm-contract-challenge` (draft 23) has the settings file: the pass entry and the board's captcha entry, each excluding the other, so a holder posts at once and everyone else gets the captcha. On the host that runs the boards, for one private test board first:

```sh
bitsocial challenge install @bitsocial/evm-contract-challenge
bitsocial community get <board address> > board-before.json
jq -e '{settings: {challenges: .settings.challenges}} | select(.settings.challenges != null)' board-before.json > restore.json
```

If `jq` prints an error or `restore.json` is empty, stop: the backup holds no challenge list. `bitsocial community edit <board address> --jsonFile restore.json` is the way back; the full `board-before.json` is not accepted as an edit.

Save the README's settings as `challenges.json`. Put the address of the pass in `address` (`$PASS5` for a 5chan board; `$GOLD` for a Seedit community, with the error text changed) and set `rpcUrls`. In the `text-math` entry, replace the name and the options with those of the captcha entry this board has today, which is in `restore.json`, and keep `{ "challenges": [0] }` in that entry's `exclude` list: without it holders still get the captcha. If the board's captcha entry has other `exclude` rules, for example for moderators, keep them there and copy them to the pass entry too. Do not copy the captcha's options to the pass entry: the edit is refused for an option the pass challenge does not declare. Then:

```sh
bitsocial community edit <board address> --jsonFile challenges.json
```

`--jsonFile` replaces the board's whole list of challenges, and the change applies at once. Post once with a holder (no captcha) and once without (captcha), then repeat for the other boards. Read decision 9 of step 0 first: the contract cannot limit how many identities post with one pass (integration-3).

### 9.8 Seedit (about an hour of work, and one release)

952 (the purchase page), 953 (directory voting) and 961 (votes decide what the short links open) were merged on 2026-12-28. Left are draft 954 (Gold on sale) and draft 955 (votes on mainnet), in that order. Merge both of them with a merge commit, `gh pr merge <number> --repo bitsocialnet/seedit --merge` or "Create a merge commit" in the browser. After a squash the next branch conflicts with `master` in files both of them added. The commands run in `~/seedit-launch` on the Node version of `.nvmrc`, with the variables of 9.1 set. Read decision 7 of step 0 first.

Release Seedit once, after item 6. `master` already holds directory voting, so a release before that shows the votes of the test network, which Gold cannot cast.

1. **Gold on sale.** Finish draft 954:

   ```sh
   cd ~/seedit-launch
   git fetch origin
   gh pr checkout 954
   git merge --no-edit origin/master
   corepack yarn install --immutable
   sed -i '' "s/0x0000000000000000000000000000000000000000/$GOLD/" src/lib/gold-deployment-id.ts
   grep -c 0x0000000000000000000000000000000000000000 src/lib/gold-deployment-id.ts
   grep -c "1:$GOLD" src/lib/gold-deployment-id.ts
   corepack yarn exec vitest run src/lib/gold-deployment-id.test.ts
   git commit -m "feat(gold): set the address of Seedit Gold on Ethereum mainnet" src/lib/gold-deployment-id.ts
   gh pr edit 954 --base master
   git push
   gh pr ready 954
   ```

   Expected: the merge has no conflicts, the counts are `0` and `1`, and both tests of the file pass. One of them fails on purpose while the placeholder is in the file. Changing the base before the push makes the push start the full checks. Merge 954 when they pass, and do not release yet. Once 954 is merged and released, a blank `VITE_GOLD_DEPLOYMENT` no longer takes Gold off sale; the way back is to revert that merge and release again. The production build must not set `VITE_GOLD_DEPLOYMENT`: it overrides the default and no test catches that.

2. **Put the Gold address in the Seedit voting manifest. Do not merge yet.** Draft `bitsocialnet/lists` 17 adds the manifest, one contest for each of the 11 directories.

   ```sh
   cd ~/lists-launch
   gh pr checkout 17
   sed -i '' "s/0x0000000000000000000000000000000000000000/$GOLD/g" seedit-directory-criteria.jsonc README.md
   grep -c 0x0000000000000000000000000000000000000000 seedit-directory-criteria.jsonc README.md
   node $MINTPASS/scripts/launch/derive-criteria.mjs ~/5chan-launch/node_modules/@bitsocial/pubsub-voting/dist/index.js seedit-directory-criteria.jsonc '^seedit-dir-(.+)-vote-\d+$' $GOLD
   git commit -am "chore: gate the Seedit directory contests with the mainnet Seedit Gold"
   git push
   git rev-parse HEAD
   ```

   Expected: both counts are `0`; the script prints 11 contests, 11 unique ids, chain `1`, `300`, `720`, one gate, `"gateIsExpectedContract": true`, and exits 0. Do the replacement on this branch as it is, before it is combined with the 5chan draft: both drafts use the zero address as their placeholder in `README.md`, and with both lines in one file a single `sed` would write one contract into both.

3. **Seeders.** By default a seeder reads only the 5chan manifest, so without this nothing seeds Seedit's contests. On every seeder, name both files, with the commit hash the last command printed:

   ```sh
   VOTES_MANIFEST_SOURCES=https://raw.githubusercontent.com/bitsocialnet/lists/master/5chan-directory-criteria.jsonc,https://raw.githubusercontent.com/bitsocialnet/lists/<commit>/seedit-directory-criteria.jsonc
   ```

   Restart and wait for the 11 `joined` lines whose contest id starts with `seedit-dir-`; a line `failed loading votes manifest source ... got status 404` means the commit hash is wrong. The mainnet endpoints of 9.4 serve these contests too. After item 5, replace `<commit>` with `master` and restart again.

4. **Directory voting into `master`.** Done: 953 was merged on 2026-12-28.

5. **Merge the manifest.** Mark `bitsocialnet/lists` 17 ready and merge it.

   ```sh
   curl -s https://raw.githubusercontent.com/bitsocialnet/lists/master/seedit-directory-criteria.jsonc | grep -c $GOLD
   ```

   Expected: `1`, a few minutes after the merge at the latest. No released Seedit reads this file yet, so nothing changes for users until item 6. After that release the file is a live switch like the 5chan one: every later change to it moves all clients to new contests.

6. **Bundle the manifest and release.** Finish draft 955:

   ```sh
   cd ~/seedit-launch
   git fetch origin
   gh pr checkout 955
   git merge --no-edit origin/master
   corepack yarn install --immutable
   corepack yarn sync:directories
   grep -c 0x0000000000000000000000000000000000000000 src/data/seedit-directory-criteria.jsonc
   grep -c $GOLD src/data/seedit-directory-criteria.jsonc
   git commit -m "chore(directory voting): set the Seedit Gold address in the bundled vote manifest" src/data/seedit-directory-criteria.jsonc
   corepack yarn test run
   gh pr edit 955 --base master
   git push
   gh pr ready 955
   ```

   Expected: `sync:directories` prints `Mirrored seedit-directory-criteria.jsonc (11 contests)`; if it prints `Could not mirror`, the download failed and the old file was kept, so run it again. The counts are `0` and `1`. The last lines of the suite must show no `failed` (2,302 passed and 8 skipped in the rehearsal). One `not ok` block from `scripts/visual-qa` earlier in the output is known and does not fail the run. The suite includes one test that fails while the gate is the placeholder, and one that fails if the Gold on sale and the Gold that gates votes differ. Merge 955 when its checks pass, and release Seedit.

   From this release Gold is on sale, and accounts on the older built-in wallet read that Gold is not sold for them yet (decision 8). Check the published app: open `https://seedit.app/#/gold`, see both plans with prices, start a payment, compare the contract address the wallet shows with `$GOLD`, and reject.

   From this release, directory pages also say that Seedit Gold holders can vote, tallies start at zero, and votes order each directory's page. With the Gold of step 7, vote on one directory page and see from a second browser that the vote is counted. No vote was cast on Seedit before this one, on any network.

### 9.9 Afterwards (15 minutes)

- Step 8, if not done: the deployment records and the addresses on mintpass.org (draft `bitsocialnet/mintpass` 47).
- `bitsocialnet/evm-contract-challenge` draft 23 names the two contracts as placeholders in its README. In a clone of that repository:

  ```sh
  gh pr checkout 23
  sed -i '' "s/<5CHAN_PASS_ADDRESS>/$PASS5/g; s/<SEEDIT_GOLD_ADDRESS>/$GOLD/g" README.md
  grep -c '_ADDRESS>' README.md
  grep -c $PASS5 README.md
  grep -c $GOLD README.md
  git commit -m "docs: name the deployed 5chan Pass and Seedit Gold contracts" README.md
  git push
  gh pr ready 23
  ```

  Expected: `0`, then `2` and `2`.
- `bitsocialnet/pubsub-voting` draft 92 corrects the voting docs for mainnet and has no placeholder. Mark it ready after 9.5.
- Update the seeder README sample for mainnet: of the two endpoints it names, publicnode refuses old state and drpc serves it but limits the rate.

## If a contract has to be replaced

Nothing in a deployed MintPass can be repaired. If a defect is found, if the price feed is retired or misreports (oracle-1, oracle-3), or if sales were ended by mistake, the remedy is a second deployment. That is the plan of step 0, decision 3: the replacement is deployed, the first contract is declared no longer supported, and the communities move to the new one. The two maintainers, who control the payout Safe, decide it (step 0).

1. **Deploy the replacement** with steps 2 to 8 of this runbook, in a new clone in a new folder (step 2 clones into `~/mintpass-deploy`, which exists by then), with `D` and `DEPLOYMENT` set to the new key. Step 2's check that there is no `deployments` folder does not apply: the records of the first passes are there and must stay, so in step 3 run `rm deployments/*-hardhat.*` in place of `rm -r deployments`. `deploy/config.ts` needs a new deployment key, because the script refuses a pass that already has a record. Extend the `DeploymentKey` type and the pinned list in `test/config.test.ts` in the same change. The checksum of `deploy/config.ts` in step 2 then changes; the init code hashes stay the same only if name, symbol, payout, feed, staleness, plans and the contract code do. If the contract itself is changed, the `node` line and the first checksum of step 2 change as well: review the new build and pin its values before deploying. The init code hashes of step 4 hold only for the first two passes. For a replacement, compute the expected ones with the command of row M17 in [launch-status.md](launch-status.md) and the replacement's constructor values, and use those in steps 4 and 6. If the payout changes, replace the address in steps 2, 5 and 7 as well.
2. **Re-issue the passes that were paid for.** The old contract's `Purchased` logs list every purchase with its holder and plan:

   ```sh
   cast logs --address <old contract> --from-block <blockNumber in its deployments record> --rpc-url $MAINNET_RPC_URL 'Purchased(address indexed payer,address indexed to,uint256 indexed tokenId,uint256 planId,uint256 paidWei,uint256 expiresAt)'
   ```

   Public endpoints refuse long block ranges. Use an endpoint with an access key, or repeat the command with `--from-block` and `--to-block` in steps the endpoint allows. The Events tab of the contract on Etherscan is the fallback.

   Decide first which purchases to honour. After a price error (oracle-3) the logs include the purchases made at the wrong price: compare each `paidWei` with what the plan cost at that block, and leave out the ones the replacement is meant to undo. Then work out when each remaining holder's pass should end. If you honour all of a holder's purchases, that is `expiresAt(tokenId)` on the old contract. If you left some out, replay the ones you honour in block order with the contract's own rule: each purchase adds its plan's length to the later of the expiry so far and the timestamp of its block. Read a block's timestamp with `cast block <number> -f timestamp --rpc-url $MAINNET_RPC_URL`. Do not subtract the excluded time from the old expiry: that never gives a later date than the replay and often an earlier one, so it takes paid time from the holder. One `purchase` gives one plan, at most three years, so a holder who renewed needs several purchases to get back to their expiry, up to the ten-year limit.

   For each holder, the payout Safe calls `purchase(holder, planId)` on the new contract, as many times as that holder needs, with the quote plus a margin, for example 20%: the value is fixed when the owners sign, and the price can move before the transaction is executed. The price and the excess both return to the Safe in the same transaction, so it only needs to hold the value during the call, and a re-issue costs gas only. Each one is a Safe transaction with the threshold of signatures, so batch them. Re-issued passes get new token ids and a new `sinceOf`, and their length is a whole number of plans, so a holder ends up with at least the time they had left, not exactly it. A reviewing agent ran this once on a fork through this Safe's own `execTransaction`: about 188,000 gas with the exact quote and 196,000 with twice the quote, nothing left the Safe but gas. It is not a row of the status table.
3. **Voting.** Change the gate contract in the criteria manifest. That gives every contest a new topic, so votes start again. The criteria can combine two contracts with an `any` rule if both must count for a time. This was not run.
4. **Captcha-free posting.** Replace the address in each board's challenge settings. To accept both contracts for a time, add a second pass entry and give all three entries `exclude` rules that name the other two. This follows from how `exclude` works and was not run.
5. **Apps.** Release with the new deployment id. Clients on older releases keep selling the old contract until they update, and the old contract cannot be switched off unless the payout hands its role to an address that can neither be paid nor call `proposePayout`, which ends its sales for good (money-1). That address has to call `acceptPayout` itself, so it must be a contract written for this; proposing a dead address changes nothing. Decide that separately.

## After the launch

- Purchases revert while the price feed's last answer is older than `maxStaleness`, and for good if Chainlink retires this proxy or restricts who may read it (oracle-1). Existing passes stay valid to their expiry.
- A handover of the payout must be rehearsed on a fork first, including one purchase and one `proposePayout` from the new payout. A nominee that can neither be paid nor call `proposePayout` ends sales for good (money-1).
- A holder can prepay at most ten years. A purchase that would go past that reverts.
- Renewal is a second purchase for the same address. It adds time from the later of the expiry and now.
