# Deployer review: MintPass before mainnet

Written 2026-12-22 for whoever deploys 5chan Pass and Seedit Gold. Read it before running `scripts/deploy.ts` against mainnet. A deployed MintPass cannot be changed, paused or upgraded, so everything below has to be settled first.

This file is public. It names no signers, no Safe addresses and no private arrangements.

All the work described here was done by AI agents. No human auditor has read the contract. Section 6 says what that is worth and what it is not.

## Outcome

- **The contract does not need to change before deployment.** That is a conclusion from the evidence below, not a proof. 33 findings survived verification. None is a bug in `contracts/MintPass.sol`. None lets anyone take a buyer's or the payout's money. The one path to cheap passes needs the Chainlink feed itself to publish a wildly wrong price (oracle-3). My own reading and runs found no further defect.
- **Four things need a decision or an action before you deploy** (section 2, group A): which commit is deployed and how you prove it, the `maxStaleness` value, proof that the payout address is the Safe you mean, and an explicit `DRY_RUN=1` in every dry run.
- **Deploying makes a list of properties permanent** (section 3). Thirteen findings are properties of that kind (group B). I recommend accepting each, but they have to be accepted on purpose, because none can be revisited.
- **Paid audit: no-go on a full audit before 2026-12-31.** Deploy on this evidence under the conditions in section 6. One of them is a short fixed-scope review by one independent auditor, bought as early as one can be booked.

## 1. What was reviewed and how

### What

| Item | Value |
|---|---|
| Contract | `contracts/MintPass.sol` at commit `38181a4a694b0b134c0d0a7de2e8b1e102ee5e4d` (2026-12-14, "record when an address first bought a pass"). 383 lines, 211 without comments and blank lines. sha256 `2fdb0800bcfbf08dff534f298ae1e6ff7c18dd4d51f8d9867137b66ab9d589e8` |
| Build settings | solc 0.8.30+commit.73712a01, optimizer on, 200 runs, EVM version prague, no viaIR. OpenZeppelin Contracts 5.6.1 |
| Build output | Runtime bytecode 9,787 bytes. Creation bytecode 11,618 bytes. keccak256 of the Hardhat artifact's creation bytecode: `0x1b7253d8fca67ea602291d74464959b477bf41ab015756da763bf68ae29a1ee7` |
| Config | `deploy/config.ts`, sha256 `57b26ac4c7797ece00347c223ea235aedeeccd5cc0ebd163292f43c93acb525c`. Mainnet feed `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`, `maxStaleness` 7,200 s. Plans: 365 days for $30.00 and 1,095 days for $60.00. Names and symbols: "5chan Pass" (5PASS), "Seedit Gold" (SGOLD) |
| Deploy script | `scripts/deploy.ts` (sha256 `d41d5253cf712c6b0676433febb3f8a9eb4f2d172b490612c65ce5922fe06ed4`) and `scripts/deploy-record.ts` (sha256 `21d83b2e566cceb1f6c71dea5426b430aef52aa7fae01cc9342149eefef2b6b9`) |
| Review branch | `codex/test/deployer-review` at `facb15f47ea5cf4d3398ca07c4a97947f78f34aa`. It adds tests and docs only: `git diff --stat 38181a4 HEAD -- contracts deploy scripts/deploy.ts scripts/deploy-record.ts hardhat.config.ts` prints nothing |
| Not on `master` | `38181a4` is not an ancestor of `origin/master` (`eb54741`). The contract on `master` has no `sinceOf` and was not reviewed here. See deploy-1 |

### How

1. **Test suite.** Hardhat unit tests with 100% coverage of the contract. A Foundry suite of 64 stateless tests, 49 of them fuzz tests at 20,000 runs each, and one stateful campaign that checks 13 invariants after every call of 512 runs of at least 500 random calls each (purchases, gifts, renewals, time jumps, feed updates and failures, payout handovers, transfer attempts, reentry attempts, forced ETH). A check that Hardhat and Foundry produce the same bytecode, so the tested code is the deployed code. Fork tests against the real Chainlink proxy on a local copy of mainnet. Two mutation checks: single-line faults seeded into scratch copies of the contract, 45 by the suite's author and 74 by the fresh reviewer, to see whether the suite notices each.
2. **Five lenses.** Five reviewers each read the contract, config, deploy script and docs from one angle: money (ETH flows, reentrancy, payout), oracle (feed, price maths, staleness), token (ERC-721 and ERC-5192 behaviour, soulbound rule, metadata, storage), deploy (script, config, procedure, docs) and integration (the voting rule, the posting challenge, the 5chan purchase branch, RPC endpoints). Each worked on a byte-identical scratch copy and wrote its own tests.
3. **Verification.** Every finding went to two independent verifiers, one checking the code claim and one checking whether it matters to a deployer. Each re-derived it with its own commands. 39 findings were raised, 6 were refuted as duplicates (section 4), 33 remain.
4. **Reproduction.** 23 of the 33 are pinned by a test in this repository that passes on today's behaviour and says what deploying it accepts. 6 have no test here and were re-run by command for this review (section 1). 4 are not reproduced from this repository: integration-2, integration-3, integration-10 and deploy-12 (see the end of section 2).
5. **This review.** I read the contract, config, deploy script, every test file and the git history, ran every suite myself, re-ran the read-only checks against mainnet and Sepolia, judged each finding, and added the checks marked "new" below.

### Commands and results

Everything in this table I ran myself on 2026-12-22 on one machine: macOS 27.0.1 (arm64), Node 26.12.1, Yarn 4.17.1 through Corepack, Hardhat 2.29.1, forge 1.10.1, ethers 6.17.0. No transaction was sent to any public chain. No `.env` file exists in the checkout and no deployer key was set. `git status --short` was empty before and after every run.

| Command | Result |
|---|---|
| `yarn test` | exit 0. 91 passing, 5 pending (the fork tests), 0 failing |
| `yarn typecheck` | exit 0 |
| `yarn coverage` | exit 0. 72 passing (it runs `test/MintPass.test.ts` only). `MintPass.sol`: 100% statements, branches, functions and lines |
| `yarn test:fuzz` | This row is the run at commit facb15f, before the test of the feed's round fields was added; with it the suite is 77 tests, 64 stateless and 49 fuzz, and the run on the final branch is in `docs/launch-status.md`. Exit 0 in 68 s. 76 tests passed, 0 failed: 12 findings tests, 63 stateless tests (48 fuzz tests at 20,000 runs), 1 invariant campaign. "invariants (runs: 512, calls: 256000, reverts: 0)". Each of the 20 handler actions was called 12,614 to 12,988 times. Over the campaign: 52,236 purchases (9,513 first mints, 18,009 renewals, 24,714 restarts after a lapse, 36,218 gifts, 39,041 with a refund), 31,587 purchases correctly refused, 17,082 payout changes, 17,400 transfer attempts, 17,270 approval attempts, 4,774 reentry attempts, 17,157 forced deposits. "ok: all 512 full runs sold, renewed, expired and rotated; every counter above is non-zero". No seed is pinned, so the counters differ from run to run, and forge 1.10.1 makes more handler calls than runs times depth |
| `yarn hardhat compile --force`, `forge build --force`, `yarn check:bytecode` | "deployed bytecode: hardhat 9734 + 53 bytes, foundry 9734 + 53 bytes (code + metadata): code identical, same compiler". "creation bytecode: hardhat 11565 + 53 bytes, foundry 11565 + 53 bytes (code + metadata): code identical, same compiler" |
| `node -e 'const {ethers}=require("ethers");const a=require("./artifacts/contracts/MintPass.sol/MintPass.json");console.log((a.deployedBytecode.length-2)/2,(a.bytecode.length-2)/2,ethers.keccak256(a.bytecode))'` | `9787 11618 0x1b7253d8fca67ea602291d74464959b477bf41ab015756da763bf68ae29a1ee7` |
| `yarn test:fork` (public RPC, local fork) | 5 passing, including oracle-1 and oracle-4. "ETH/USD = $1485.77502865, answer age 25s". Plan 0 quoted 0.020191482170257298 ETH. "gas: first mint 145025, renewal 76348" |
| Mutation check: the suite author's script on a scratch copy, 45 faults, `forge test` per fault. The script and the fault list are not in this repository, so this row cannot be re-run from it | 45 of 45 faults detected by the stateless tests. The invariant campaign alone detects 35; the 10 it cannot see (seven constructor checks, two unchecked casts, `updatedAt == 0`) are caught by the stateless tests |
| Second mutation check, by the fresh reviewer with its own 74 faults (also kept outside this repository) | 72 of 74 detected. Two survived every suite: staleness measured from `startedAt` instead of `updatedAt`, and an added check that `answeredInRound` equals `roundId`. The mock feed returns one value for each pair, so no test could tell them apart. `test/foundry/MintPass.feedFields.t.sol` was added for this and fails on both (20,000 runs pass on the real contract). The same run showed that `tokenURI` escaping and the shape of the ABI are checked only by `yarn test`, not by the Foundry suite |
| `forge lint contracts/MintPass.sol` | 11 warnings, all patterns the contract uses on purpose: plain ETH sends, `block.timestamp`, `_mint` without a receiver callback, a revert inside a loop, one cast, one unused return value, two addresses not checked for zero |
| `git merge-base --is-ancestor 38181a4 origin/master` | exit 1. `git show origin/master:contracts/MintPass.sol \| grep -c sinceOf` prints 0. `git ls-remote origin` shows `master` at `eb54741` |
| `cast call` on the mainnet feed (block 26688208) | `description()` "ETH / USD", `decimals()` 8, `accessController()` zero, `phaseId()` 7. The current aggregator reports `minAnswer()` 1 and `maxAnswer()` 2^176 - 1. Answer 148577502865 |
| `cast rpc eth_config` on mainnet and Sepolia | Mainnet: current fork activated at 1767747671, no next fork scheduled. Sepolia: a newer fork activated at 1791294816 with two system contracts mainnet does not have |
| `cast rpc eth_estimateGas` for init code returning 1,000 and 9,000 bytes | Mainnet 256,362 and 1,869,970 gas. Sepolia 1,752,938 and 14,092,503 gas. That is about 202 gas per code byte on mainnet and 1,542 on Sepolia |
| `DEPLOYMENT=5chan-pass PAYOUT_ADDRESS=<an address with no code> DRY_RUN=1 yarn deploy --network mainnet`, no key set | "DRY RUN (nothing will be sent)". "deploy gas 2365252 (~0.00066 ETH at 0.281 gwei max fee)". Feed "ETH / USD", 8 decimals, answer age 504 s against max 7200 s. The payout line shows the bare address with no warning |
| The same with `DEPLOYMENT=seedit-gold` | "Seedit Gold" (SGOLD), 365 days for $30.00 and 1095 days for $60.00, deploy gas 2365264, nothing sent |
| The same with `--network sepolia` | deploy gas 16176325, max 86400 s, nothing sent |
| `cast code` of the Sepolia rehearsal pass, compared with this build | 9,787 bytes, identical to this build's runtime bytecode once the two immutable values are masked |
| `ethers.isAddress` on mistyped addresses | false for a checksummed address with one digit changed, true for the same typo written all-lowercase |
| Block timestamps at head and head - 18,000 | 18,000 blocks span 216,732 s on mainnet and 3,600 s on Base Sepolia |
| `eth_call` at head - 300 and head - 216,000 on five public mainnet endpoints | Three answered at both depths. `1rpc.io/eth` answered at head - 300 and returned HTTP 410 at head - 216,000. `ethereum-rpc.publicnode.com` refused both as archive requests |
| `grep -rn "v2/api" node_modules/@nomicfoundation/hardhat-verify`; `ls .github/workflows` | hardhat-verify 2.1.3 uses Etherscan's v2 endpoint. At commit facb15f the only workflow was `claude-code-review.yml` and nothing ran the tests. The test workflow was merged into this branch afterwards (deploy-13) |
| Feed history recomputed from the oracle reviewer's saved round data (rounds not fetched again) | 107,766 updates from 2021-04-07 to 2026-12-22. Longest gap 4,283 s; none above 7,200 s. The answer fell by more than 1% between consecutive updates 589 times (0.55%), more than 3% 17 times, more than 5% twice. Inside any 2 hours the largest fall was 29.08% and the largest rise 34.23%; inside any 25 hours 43.21% and 50.68% (all in May 2021) |
| New: Solidity's list of known compiler bugs for 0.8.30, each checked against this build | 13 listed. 11 cannot apply: 6 need viaIR (among them the only one rated high, which concerns transient storage), 1 needs ABI coder v1, 1 needs a recursive struct, 1 needs `delete` on a `bytes` memory element (the only `delete` in the 21 compiled sources is `delete pendingPayout`), and 2 need a custom storage layout or an array at the very end of storage. The other two are Yul optimizer bugs in the steps LoadResolver, EqualStoreEliminator and UnusedStoreEliminator. I recompiled the exact Hardhat compiler input with solc 0.8.30 and those three steps removed: creation and runtime code came out identical to production, so those steps change nothing in this build and neither bug can affect it |
| New: OpenZeppelin Contracts security advisories (`gh api`) | 20 published. The newest is from 2025-07-17 and was fixed in 5.4.0. None is open for `@openzeppelin/contracts` 5.6.1, which is the latest release |
| New: scratch test, the payout buys passes for a holder (plain address as payout) | Pass. The payout's balance is unchanged after an exact and an overpaid purchase, so re-issuing passes from the payout costs gas only |
| New: comment-only edit of the contract in a scratch copy | The creation bytecode hash changes while the code without the metadata trailer stays identical. The pinned hash therefore only matches a byte-identical source |
| `which slither aderyn myth halmos echidna medusa` | None installed. No static analyser other than `forge lint` was run during the review. Slither and Aderyn were run afterwards, on 2026-12-24: [STATIC-ANALYSIS.md](STATIC-ANALYSIS.md) |

## 2. Findings

23 findings are pinned by a passing test in this repository, 6 were re-run by command, and 4 are not reproduced from this repository (integration-2, integration-3, integration-10, deploy-12; see the end of this section). None was refuted, so none is dropped. Severity is for this contract and this configuration: critical means loss of buyer or payout funds or free unlimited passes, high means sales bricked forever or passes well below price, medium means bounded or recoverable, low means an edge-case surprise.

By severity: 1 medium, 14 low, 18 info. By kind: 17 design risks, 11 tooling, 5 docs, 0 bugs.

Test files: `test/foundry/Findings.t.sol` (Foundry), `test/findings.test.ts` (Hardhat), `test/fork.mainnet.test.ts` (fork, runs only under `yarn test:fork`), `test/foundry/MintPass.fuzz.t.sol`.

### Group A: decide or do before deploying

| Id | Title | Kind | Severity | Status | Test | Recommended action |
|---|---|---|---|---|---|---|
| deploy-1 | Nothing ties the deployed bytecode to the reviewed commit, and `sinceOf` is not on `master` | tooling | medium | reproduced | `findings.test.ts`: "deploy-1: a MintPass build without sinceOf passes every post-deploy check, and no commit is reported" | Change the deploy procedure: name the commit, build from a clean checkout, compare with the pinned hash, call `sinceOf` after deploying. Note A1 |
| oracle-2 | A heartbeat longer than `maxStaleness` closes sales for part of every day | design-risk | low | reproduced | `Findings.t.sol`: `test_oracle_2_aDailyHeartbeat_leavesSalesOpenTwoHoursADay` | Decide the config value: keep 7,200 s or widen it. I would set 90,000 s. Note A2. Decided on 2026-12-24: 7,200 s |
| money-2 | The deploy script and rehearsal accept a payout with no code on the network without a warning, and an all-lowercase mistyped address | tooling | low | reproduced | `findings.test.ts`: "money-2: a payout with no code on the network passes the dry run and the rehearsal with no warning" and "money-2: a payout that rejects ETH passes the dry run and every post-deploy check" | Change the deploy procedure: prove the payout on mainnet by hand before the dry run. Note A3 |
| deploy-2 | `DRY_RUN=0` in `.env` makes the documented dry-run command live | tooling | low | reproduced | `findings.test.ts`: "deploy-2: DRY_RUN=0 in .env turns the documented dry-run command into a live deploy" | Change the deploy procedure: write `DRY_RUN=1` in every dry-run command and keep `DRY_RUN` and the key out of `.env`. Note A4 |

**A1, deploy-1.** The reviewed contract is the one at `38181a4`, which is on the `pass-since` branch and not on `master`. `docs/LAUNCH.md` line 9 says the contract is on `master`. The deploy script prints no commit, and its eight post-deploy checks pass for a build without `sinceOf`. Deploying from `master` out of habit would create a permanent contract without `sinceOf`, and nothing would say so. Do this:

1. Decide which commit is the mainnet contract and write its hash down, as step 2 of the [launch runbook](https://github.com/bitsocialnet/mintpass/blob/20cf7a199c0eda6e7e33f0d4ee18a8571d25a936/docs/DEPLOY-RUNBOOK.md) does. Merging the `pass-since` branch is your decision. This review covers only the contract at `38181a4`.
2. Deploy from a clean checkout of that commit: `git status --short` prints nothing and `git rev-parse HEAD` prints the hash you wrote down.
3. Before sending, run `yarn hardhat compile --force` and the `node -e` line from section 1. It must print `9787 11618 0x1b7253d8fca67ea602291d74464959b477bf41ab015756da763bf68ae29a1ee7`. The hash covers `MintPass.sol` and every source it imports, byte for byte, comments included, plus the compiler settings. It does not cover the four test doubles in `contracts/test/`, which are compiled but never deployed. If it differs, stop and find out why.
4. The script prints an `init code hash` line (creation bytecode plus constructor arguments). For the same payout it should be the same in the fork rehearsal, the mainnet dry run and the live run. A verifier saw that; I did not repeat the comparison.
5. After deploying, call `sinceOf` on the new contract for an address that has never held a pass, such as the zero address, which never can. An address whose pass has expired will not do: its `balanceOf` is 0, but `sinceOf` still returns the time of its first purchase. It returns 0 on the right build and reverts on a build without it. Then verify on Etherscan as an exact match.

The [launch runbook](https://github.com/bitsocialnet/mintpass/blob/20cf7a199c0eda6e7e33f0d4ee18a8571d25a936/docs/DEPLOY-RUNBOOK.md) turns these steps into commands. It deploys from `master` once the `pass-since` branch, the test workflow and this review are merged: the same contract build as `38181a4`, on a commit that also defines `yarn test:fuzz` and `yarn check:bytecode`, which `38181a4` itself does not.

Later, not required for this deployment: have the script print the commit, a dirty flag and the creation bytecode hash, and add `sinceOf` to its checks.

**A2, oracle-2.** `maxStaleness` is immutable. At 7,200 s the contract sells only while the feed's last update is under two hours old. That fits today's feed: Chainlink lists a 3,600 s heartbeat and a 0.5% deviation trigger (reported by the reviewers from Chainlink's directory), and the longest gap in the 5.7 years of history I recomputed is 4,283 s. But the heartbeat is an off-chain setting Chainlink can change without touching the proxy, and Chainlink runs 24 hour heartbeats on other feeds. If this feed ever moved to one, sales would be open only in the two hours after each update and the only repair would be a new deployment. The test shows the mechanism: with one update a day, `quote` works in 6 of 72 hourly samples.

The two choices:

- **Keep 7,200 s.** If the feed is late, sales pause and resume by themselves. You depend on the heartbeat staying near an hour for as long as the contract sells.
- **Widen to 90,000 s (25 hours).** Sales survive a 24 hour heartbeat. The cost: if the feed stops for hours while ETH moves, passes sell at a price up to a day old. A buyer then gets a discount equal to ETH's fall in that window, or overpays by its rise. The largest moves in the history are a 29% fall and a 34% rise inside 2 hours, and a 43% fall and a 51% rise inside 25 hours. Passes cannot be resold, so this is a discount on a $30 or $60 pass during an outage that has not happened once in the history, not a giveaway.

I would widen it, by a small margin: the first failure is permanent and the second is brief and bounded. Either choice is defensible. What should not happen is deploying 7,200 without having chosen it. While the feed works normally the two settings behave the same.

**Decided on 2026-12-24: the maintainer keeps 7,200 s.**

If you change it: `deploy/config.ts` line 36 and the comment above it, `test/config.test.ts` line 20, `MAX_STALENESS` in `test/foundry/utils/MintPassFixture.sol`, `README.md` line 125 and the oracle-2 test in `test/foundry/Findings.t.sol`, which pins the two-hour behaviour and fails at 25 hours; then every suite again. A patch with exactly these edits, and with the oracle-2 test rewritten for the new value, was `scripts/launch/max-staleness-25h.patch`. It was deleted after the decision above; its last copy is at commit `2f4ed54`, where `docs/DEPLOY-RUNBOOK.md` also lists what would differ from this document: the checksum of `deploy/config.ts`, the name of that test and the init code hashes. The bytecode and its pinned hash do not change, because the value is a constructor argument. `testFuzz_staleness_boundary` already covers every value from 1 second to 10 years, and the Sepolia rehearsal pass runs with 86,400.

**A3, money-2.** The payout address is typed by hand and the script does not check what is behind it. An address with no code accepts ETH silently, so both the dry run and the fork rehearsal pass for a mistyped address or for a Safe that exists on another network only. `docs/LAUNCH.md` line 83 says the rehearsal "proves the Safe accepts the payment"; it proves the address can receive ETH, not that it is your Safe. `ethers` rejects a mistyped address only when the address is written with its checksum capitals. Before the dry run, against mainnet:

1. `cast code <payout> --rpc-url <mainnet>` must not print `0x`.
2. `cast call <payout> "getOwners()(address[])" --rpc-url <mainnet>` and `cast call <payout> "getThreshold()(uint256)" --rpc-url <mainnet>` must print the owners and threshold you expect.
3. Paste the address in checksummed form, copied from the Safe itself and not retyped.
4. After deploying, read `payout()` from the contract and do runbook steps 6.2 and 7 (compare the values, buy one pass, see the payment arrive in the Safe) before announcing anything.

Later: make the script refuse a code-less payout on mainnet.

**A4, deploy-2.** The script treats anything except `DRY_RUN=0` as a dry run, and it loads `.env`. The dry-run command in `docs/LAUNCH.md` line 92 does not set `DRY_RUN`. If the `.env` you deploy from still holds `DRY_RUN=0` and a key from the Sepolia rehearsal, that command sends a real mainnet deployment. A value on the command line wins over `.env`, so write `DRY_RUN=1` in every dry-run command. Pass `DRY_RUN=0` on the command line for the live run only, give the key to that one terminal without typing it into a command (runbook step 4), and keep both out of `.env`. I did not read any `.env` file, so check yours.

### Group B: permanent once deployed, accept on purpose

No change is recommended for any of these. Each is here because it can never be revisited.

| Id | Title | Kind | Severity | Status | Test | Recommended action |
|---|---|---|---|---|---|---|
| token-2 | `tokenURI` has no image and there is no `contractURI` | design-risk | info | reproduced | `findings.test.ts`: "token-2: tokenURI has no image, there is no contractURI, and neither can be added" | Accept knowingly. Wallets and marketplaces will show no picture, for good. If that matters to the product it is a contract change now, with a new review and a later date |
| token-3 | Renewals change `tokenURI` but emit no ERC-4906 event | design-risk | info | reproduced | `findings.test.ts`: "token-3: a renewal changes tokenURI but emits only Purchased, with no ERC-4906 signal" | Accept knowingly. Sites that cache metadata may show an old expiry. The apps read `expiresAt` directly |
| token-4 | No `totalSupply()` or public counter | design-risk | info | reproduced | `findings.test.ts`: "token-4: there is no totalSupply; the number of passes is only in the upper bits of storage slot 6" | Accept knowingly. Count passes from the `Transfer` logs, or read storage slot 6 and shift right by 160 bits |
| money-1 | A payout that cannot be paid and cannot propose a successor ends sales forever | design-risk | low | reproduced | `Findings.t.sol`: `test_money_1_aPayoutThatCannotBePaidOrPropose_endsSalesForever`. Constructor half: `MintPass.fuzz.t.sol`: `test_payoutWithoutAReceiveFunction_blocksPurchases` | Accept knowingly, no contract change. Rule for every handover: the nominee is a Safe or a plain address, and the handover is rehearsed on a fork first, including one purchase and one `proposePayout` from the new payout. Correct `README.md` line 164, which says the block lasts "until it hands the role over" |
| oracle-1 | If the proxy stops answering the contract, sales and renewals end for good | design-risk | low | reproduced | `Findings.t.sol`: `test_oracle_1_whenTheFeedStops_salesAndRenewalsNeverComeBack`. `fork.mainnet.test.ts`: "oracle-1: the proxy's owner can refuse the pass while off-chain readers still get the price" | Accept knowingly. Add the access-control case to the README risks. Have the replacement plan of section 6 written before the first sale |
| oracle-3 | A too-high answer sells ten-year passes for wei to any number of addresses | design-risk | low | reproduced | `Findings.t.sol`: `test_oracle_3_aTooHighAnswer_sellsTenYearsForWeiToAnyNumberOfAddresses` | Accept knowingly, no contract change. This is the worst outcome in the review and is rated low for likelihood only. Same replacement plan. Reword `README.md` line 165: `MAX_PREPAID` limits a feed error per address, not in total |
| integration-6 | Prices are fixed, and only the payout can end sales | design-risk | low | reproduced | `Findings.t.sol`: `test_integration_6_pricesAreFixed_andOnlyThePayoutCanEndSales` | Accept knowingly. Write the sales-ending procedure next to the handover instructions, so it is never done by accident |
| deploy-7 | A standing payout proposal never expires: a recovery path and also a takeover right | design-risk | info | reproduced | `Findings.t.sol`: `test_deploy_7_aStandingProposalCanBeAcceptedYearsLater` | Decide whether to keep a proposal to a second Safe pending as a recovery path. This can be decided after deploying |
| integration-4 | A directory vote costs the pass price, with no limit per payer | design-risk | info | reproduced | `Findings.t.sol`: `test_integration_4_onePayerFundsAnyNumberOfHoldersInOneCall` | Accept knowingly. N votes cost N times $30 a year, and one payer can fund them all |
| integration-5 | A pass on a lost key cannot be moved or refunded | design-risk | info | reproduced | `Findings.t.sol`: `test_integration_5_aPassOnALostKey_cannotBeMovedOrRefunded` | Accept knowingly. The purchase screens must say so before payment |
| integration-7 | `sinceOf` is the first purchase, not tenure | design-risk | info | reproduced | `Findings.t.sol`: `test_integration_7_sinceOf_doesNotTellALapsedHolderFromALoyalOne` | Accept knowingly. Fine for a "holder since" label. Do not use it alone as a vote weight |
| money-3 | ETH forced into the contract can never leave | design-risk | info | reproduced | `Findings.t.sol`: `test_money_3_forcedEth_neverLeaves` | Nothing. Never treat the contract's ETH balance as meaningful |
| token-5 | The zero address as sender can create an unpaid token and block first purchases (unreachable on mainnet) | design-risk | info | reproduced | `MintPass.fuzz.t.sol`: `testFuzz_zeroSender_transferFromOfAnUnmintedId_createsTheToken`, control `testFuzz_zeroSender_onlyTheZeroSenderGetsThrough` | Nothing for mainnet. No transaction can come from the zero address, and OpenZeppelin's own `Ownable2Step` and `ERC721` rely on the same fact. Note it if the contract is ever offered for other chains |

**On oracle-3.** If the feed ever reported an absurdly high ETH price, both plans would cost a few wei and anyone could buy ten years for as many addresses as they like until the answer was corrected. The live aggregator accepts any answer from 1 to 2^176 - 1, so nothing upstream would stop it. In 107,766 updates since April 2021 no two consecutive answers differ by more than 5.8%. I do not recommend a contract change: a fixed upper bound on the answer either sits far above the market and limits little, or sits close and becomes a permanent off switch the day ETH passes it. No money would be lost. The damage would be to the gates: votes and captcha-free posting for wei. The answer is the replacement plan: point the gates at a new deployment and re-issue passes to the buyers who paid a real price, which the `Purchased` logs show.

**On oracle-1.** Two ways the feed can end sales with nobody at fault here: Chainlink stops updating or retires this proxy, or the proxy's owner turns on read access control, after which contracts are refused while off-chain readers still see the price. Existing passes stay valid to their expiry in both cases. Nobody can renew.

### Group C: deploy-day procedure

| Id | Title | Kind | Severity | Status | Test | Recommended action |
|---|---|---|---|---|---|---|
| deploy-4 | The refuse-to-redeploy guard sees only its own checkout | tooling | low | reproduced | `findings.test.ts`: "deploy-4: a second checkout has no record and deploys the same pass again" | Run both mainnet deployments from one named checkout and commit the `deployments/` record straight after each |
| deploy-5 | An underfunded deployer leaves a `broadcasting` record | tooling | low | reproduced | `findings.test.ts`: "deploy-5: an underfunded deployer gets a warning, then a failed send and a broadcasting record" | Fund the deployer for both deployments with margin before the first. Treat the script's balance WARNING as a stop |
| deploy-9 | What the constructor does not check | design-risk | info | reproduced | `Findings.t.sol`: `test_deploy_9_whatTheConstructorDoesNotCheck` | Deploy only through `scripts/deploy.ts`. The script, not the constructor, is what checks the feed, the names and the plans |
| oracle-4 | On a live network no deploy check makes the contract read the feed | tooling | info | reproduced | `fork.mainnet.test.ts`: "oracle-4: the aggregator's address passes every feed check and deploys a pass that can never sell" | Straight after deploying, call `quote(0)` and `quote(1)` on the new contract and compare them with the dry run |
| money-4 | Sepolia prices contract creation far above mainnet | tooling | info | no-test-possible | none (a property of two live networks) | The mainnet dry run is the only gas reference. On deploy day check that `eth_config` on mainnet still reports no next fork |
| deploy-11 | `deploy:fork` and `test:fork` ignore RPC URLs set in `.env` | tooling | info | reproduced | `findings.test.ts`: "deploy-11: yarn deploy:fork ignores the RPC URLs set in .env" and "deploy-11: yarn test:fork ignores the RPC URLs set in .env" | Export `MAINNET_RPC_URL` in the shell for the fork rehearsal, or accept that it uses the public default |
| deploy-12 | Etherscan verification has never been run against the real API | tooling | info | no-test-possible | none (needs an Etherscan API key) | Verify the Sepolia rehearsal pass first. It sends no transaction and proves the key and the command |
| deploy-13 | No CI workflow ran the tests on this branch | tooling | info | no-test-possible | none (absence of a workflow file) | Closed on this branch after the review: the test workflow, its own pull request against `master`, was merged in at e0f6a1d, and GitHub run 51171509789 passed on Ubuntu 22.04, Node 24.24.0 and forge 1.11.0 (91 Hardhat tests, 77 Foundry tests, 5 fork tests, 100% coverage). It does not run `yarn check:bytecode`. On deploy day still run `yarn test`, `yarn typecheck`, `yarn test:fuzz`, `yarn test:fork`, `yarn coverage`, then `yarn hardhat compile --force` and `yarn check:bytecode` on the exact commit and compare with section 1. `yarn coverage` leaves instrumented artifacts behind (26,266 bytes of creation code instead of 11,618), so the hash line of section 1 is only right after a fresh compile. The deploy script recompiles by itself: a dry run straight after coverage printed the expected init code hash |

### Group D: before the apps and the gates point at mainnet

Nothing here is fixed by deploying. All of it can be changed afterwards.

| Id | Title | Kind | Severity | Status | Test | Recommended action |
|---|---|---|---|---|---|---|
| integration-1 | Mainnet criteria reusing the Base Sepolia bucket sizes would keep votes for about 4.9 years | docs | low | no-test-possible | none (the values live in other repositories) | In the voting criteria, not here: for mainnet use `blocksPerBucket` 300 and `voteExpiryBuckets` 720, about 1 hour and 30 days, and keep the vote lifetime well under 365 days. Add the numbers to `docs/LAUNCH.md` step 4 |
| integration-3 | One pass gives captcha-free posting to any number of author identities | design-risk | low | not-reproduced-here | none in this repository; shown once from scratch files (see below) | Decide before captcha-free posting points at mainnet whether boards need a ban or a rate limit per pass wallet. No contract change either way |
| integration-8 | Some mainnet RPC endpoints do not serve the old state the gate's fallback needs | tooling | low | no-test-possible | none (state of public endpoints) | Drop or demote the endpoint that failed in the apps' mainnet voting list and check again on launch day |
| integration-10 | The docs name the built-in address as holder; the 5chan branch buys for a Token-and-PIN wallet | docs | low | no-test-possible | none in this repository | Make the docs match the app, and decide in 5chan whether a pass held by the built-in address is renewed in place |
| integration-2 | A ballot dated before expiry is admitted when first evaluated after expiry | docs | low | not-reproduced-here | none in this repository; shown once from scratch files (see below) | Reword `README.md` line 47: a ballot must name a block at which the pass was valid |
| oracle-5 | A 1% buffer can fail when the feed updates before inclusion | design-risk | info | reproduced | `Findings.t.sol`: `test_oracle_5_aFeedUpdateBeforeInclusion_canUseUpAOnePercentBuffer` | The apps send the quote plus 3 to 5% (the excess is refunded) and ask again with a fresh quote on `InsufficientPayment` |

### Group E: documentation

| Id | Title | Kind | Severity | Status | Test | Recommended action |
|---|---|---|---|---|---|---|
| money-5 | README figures are stale | docs | info | no-test-possible | none | Update `README.md` line 154: 145,025 and 76,348 gas, 9,787 bytes. Done on this branch after the review, as was the test count on line 87 |
| deploy-10 | Statements in the docs that are false on this branch | docs | info | no-test-possible | none | Fix `docs/LAUNCH.md` lines 9, 10, 65 and 112 in the change that names the commit to deploy |

### Does each test show its finding?

I read all 23 tests. Each asserts the behaviour its finding describes and passes. Where a test shows less than a title suggests:

- money-1 uses a contract that can accept the role and nothing else. A payout that burns gas and a real Safe were not run in this repository.
- oracle-1 (fork part), oracle-4: on a local fork of mainnet, acting as the proxy's owner. They show what the contract would do, not that Chainlink will do it.
- oracle-2 and oracle-3 set a mock feed to a daily update and to 2^176 - 1. They show the mechanism and say nothing about likelihood.
- token-5 uses a test cheat to send from the zero address.
- deploy-1 renames the `sinceOf` selector in a build and shows the eight checks still pass. That `38181a4` is not on `master` comes from the git commands in section 1.
- deploy-4 models two checkouts as two directories and calls the record functions directly.
- deploy-11 expands the `package.json` script line with `/bin/sh`, not with Yarn's own shell.
- integration-4 shows the contract's half only: one payer funds 200 holders in one call.

For the 10 without a test: money-4, money-5, deploy-10, deploy-13, integration-1 and integration-8 I re-ran (section 1). The other four are not reproduced from this repository. deploy-12 cannot be run without an Etherscan key. integration-2 and integration-3 were demonstrated by the test author with the real voting rule and the real posting challenge against this build on a local chain, from scratch files that are in no repository; I read those sources and did not repeat the runs. integration-10 comes from reading the 5chan purchase branch.

## 3. What becomes irreversible at deploy

Each MintPass deployment has no owner, no admin and no upgrade path. The only thing that can change after deployment is who the payout is.

### Set by the deploy transaction

| What | Planned value | If it is wrong |
|---|---|---|
| Name | "5chan Pass" / "Seedit Gold" | Shown by wallets and explorers and written into every `tokenURI`. A typo is permanent. Pinned by `test/config.test.ts`; the dry run prints it |
| Symbol | 5PASS / SGOLD | Same |
| First payout | The payout Safe | Every sale pays this address from the first purchase, and only this address can ever hand the role on. A typo, an address that is a Safe on another network only, or a contract that cannot receive ETH means lost proceeds or no sales, and nobody can repair it (money-2, money-1) |
| `priceFeed` | `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`, the mainnet ETH/USD proxy | Cannot be repointed. A wrong address means no sales at all (the aggregator instead of the proxy, oracle-4) or prices from another market. The right address means sales depend on Chainlink keeping this proxy alive, readable by contracts and fed for as long as you want to sell (oracle-1) |
| `maxStaleness` | 7,200 s | Too short for the feed's real cadence: sales closed most of the day (oracle-2). Too long: sales continue on an old price for that long after the feed stops |
| Plans | 365 days for $30, 1,095 days for $60 | There is no setter. Prices cannot be raised, lowered, discounted or withdrawn, and no plan can be added. New prices need a new deployment, while the old one keeps selling at the old price (integration-6) |

### Fixed in the code

| Property | Consequence |
|---|---|
| At most 10 years prepaid per address (`MAX_PREPAID`) | The limit is per address, not in total. A pass sold too cheaply runs up to 10 years (oracle-3) |
| Payment in ETH only, USD price converted through the feed, rounded up to the wei | No stablecoin, no other token, no other chain. Buyers carry the ETH price move between quote and inclusion (oracle-5) |
| Soulbound: transfers, approvals and burns revert | A pass on a lost or leaked key cannot be moved, re-keyed or refunded (integration-5). A gifted pass cannot be refused or removed |
| No revocation | A pass bought by a spammer, or sold for wei, stays valid to its last second. Bans have to live in the apps (integration-3) |
| No owner, no pause, no upgrade | Nobody can stop sales in an emergency, fix a bug or rescue funds. The only off switch is the payout handing its role to an address that cannot be paid. That ends sales forever and cannot be undone (money-1, integration-6) |
| One token per address, ids counted up from 1, no `totalSupply` | The number sold is readable only from logs or raw storage (token-4) |
| Expiry: `balanceOf` is 1 until `expiresAt` and 0 from that second. A renewal extends from the later of the expiry and now | The gates read exactly this. A lapsed pass restarts at the renewal; time is never given back |
| `sinceOf` is the time of the first purchase, written once | It is not tenure. A holder who lapsed for years keeps the old date, and a gift sets it (integration-7) |
| Metadata built on chain: name, description, two date attributes. No image, no `contractURI`, no base URI, no ERC-4906 event | Wallets and marketplaces show no picture and may show an old expiry after a renewal (token-2, token-3). The description sentence is fixed text |
| Payout handover: propose, then accept. A proposal never expires. The nominee is not tested for being payable | A forgotten proposal is a standing right to take over (deploy-7). A nominee that cannot receive ETH or cannot propose ends sales for good (money-1). Lost payout keys with nothing pending: proceeds go to the lost address for good |
| Each purchase pays the payout and refunds the excess in the same transaction, with all gas | The contract never holds sale money, so it cannot refund later and has no reserve. A payer contract that cannot receive ETH must pay the exact quote |
| No function sends ETH out except those two | ETH forced into the contract stays there. Sales are unaffected (money-3) |
| Anyone can buy for anyone | Gifts cannot be refused, and one payer can fund any number of holders (integration-4) |
| Events: `Transfer` and `Locked` at the first purchase, `Purchased` on every purchase | Indexers, the sold count and any future re-issue depend on exactly these logs |
| Interfaces answered: ERC-721, its metadata extension, ERC-5192, ERC-165 | The voting rule depends on interface id `0xb45a3c0e` and on `balanceOf` |
| Behaviour for a zero-address sender | Matters only on a chain or in a call context where the sender can be the zero address. Not on mainnet (token-5) |
| OpenZeppelin's own per-holder balance slot is written at each first mint and never read | A permanent gas cost on every first mint. The reviewers measured about 22,000 gas under today's mainnet rules; I did not re-measure it |
| Compiler version, optimizer settings, OpenZeppelin version, and the source text including comments | A bug found later in solc 0.8.30 or OpenZeppelin 5.6.1 cannot be patched. The verified source will always carry the comment at `MintPass.sol` lines 65-66, which reads as if `MAX_PREPAID` limits a feed error in total. It limits it per address |
| Gas use follows mainnet's future gas rules | Nothing can be tuned. Under the rules Sepolia already runs, the reviewers estimated a first mint at about 418,000 gas against 145,025 today (money-4) |

### Fixed by the act of deploying

| Property | Consequence |
|---|---|
| The contract address, on Ethereum mainnet | It goes into the apps, the voting criteria and the challenge settings. Those can be changed later. The contract behind the address cannot |
| Two separate deployments | Each is permanent on its own. Running the script again from a checkout without the record creates a second permanent contract with the same name (deploy-4). A stray one cannot be removed, only ignored |

Not fixed by deploying: Etherscan verification, the README, the apps, the voting criteria, the challenge settings, the RPC lists, and the payout (by handover).

## 4. Findings raised and refuted

Listed so that nobody raises them again as new.

| Id | Title | Why it was refuted |
|---|---|---|
| token-1 | README still carries master's bytecode size, fork gas numbers and unit-test count | The same stale README numbers as money-5 |
| deploy-3 | The script never flags a payout with no code and accepts an all-lowercase mistyped address | The no-code half is money-2. The lowercase-typo half is true and is folded into money-2 |
| deploy-6 | The 15.6M-gas Sepolia deploy is explained by Sepolia's higher price for state creation | The same explanation as money-4 |
| deploy-8 | Neither the constructor nor `acceptPayout` proves the payout can receive ETH | The same mechanism and the same test as money-1 |
| integration-9 | Sepolia rehearsal gas is not mainnet gas | The same as money-4 |
| integration-11 | The deploy script does not flag a payout address with no code | The same as money-2 |

## 5. What the reviewers checked and found correct

The lens reviewers ran these checks on byte-identical scratch copies of the contract, with their own tests. I did not re-run their scratch tests. "Re-run" marks what the repository's own suites or my commands in section 1 also cover.

**Money**

- `purchase` follows checks, effects, interactions. The only external calls before the state writes are the two feed reads. State, mint and events are complete before the payout is paid and the excess refunded.
- The reentrancy guard holds: a payout or a refunded payer that calls `purchase` again is rejected, and the outer purchase lands once and charges once. The guard clears after each call, so several purchases in one transaction work. Re-run: the invariant campaign made 4,774 reentry attempts and none succeeded.
- ETH accounting is exact: the payout receives exactly the quote, the payer gets back everything above it, and the contract ends every purchase with the balance it started with. Re-run: invariants 01 and 02 over 52,236 purchases.
- `proposePayout` and `acceptPayout` called from inside a payout's own payment only change who receives the next purchase.
- A caller that reads the pass during the payment sees the final state, and a purchase that later reverts leaves no trace.
- `msg.value` is the buyer's price cap. The contract can never keep more than was sent.
- A payer that cannot receive ETH is refused when it overpays, with nothing charged, and succeeds with the exact quote.
- Real Safes as payout on a local fork of mainnet (versions 1.3.0 and 1.4.1, including two freshly created 2-of-3 Safes): they received exactly the quote, proposed, accepted and cancelled a handover. A Safe cannot take ETH on a 2,300 gas stipend, and the contract forwards all gas.
- A payout that spends a lot of gas raises only the buyer's gas cost.
- Buying for others as a nuisance is bounded: the attacker pays the full price and the victim keeps the time. Nobody can stop another address from buying.
- The contract rejects plain ETH transfers, and the payout can never be the contract itself. Re-run in the repository suites.
- Other ways to brick sales were looked for and not found: the token counter and timestamps use checked arithmetic, a purchase does a fixed amount of work, and neither ETH transfer uses a fixed gas amount.

**Oracle**

- Both feed addresses in `deploy/config.ts` are the ETH/USD proxies of their networks. Re-run for mainnet: description "ETH / USD", 8 decimals.
- The price is an exact ceiling: never below the USD price, never more than one wei above it. Re-run: the Foundry fuzz tests compare every quote with an independent reference, and the fork test checked the real feed.
- No reachable overflow in the price maths for any answer a Chainlink aggregator can store.
- The staleness rule is exact at the boundary: accepted at `updatedAt + maxStaleness`, refused one second later. Re-run: `testFuzz_staleness_boundary`.
- Decimals are read on every call, and a swap of the aggregator behind the proxy is handled. The proxy has changed aggregator six times already; MintPass ignores round ids and `startedAt` (pinned by `testFuzz_feed_onlyAnswerAndUpdatedAtAreRead`, added after the fresh review).
- The current aggregator has no price ceiling that would freeze it above $10,000. Re-run: `maxAnswer()` is 2^176 - 1.
- A low or near-zero answer gives nothing away: the quote rises and the purchase is refused unless the buyer sent that much.
- Only Chainlink's transmitters move the answer and the feed is read through a static call, so a buyer cannot move the price or re-enter through it. Timing a purchase around an update gains at most the move between two updates.
- The deploy script's feed checks print the right values on a fork. Re-run for the mainnet and Sepolia dry runs.

**Token**

- `_update` is the single choke point. Transfers, safe transfers, approvals and operator approvals revert with `Soulbound` for the owner, strangers and the payout. No burn or mint entry point is reachable. The only state-changing functions in the ABI are `purchase`, `proposePayout`, `acceptPayout` and the three transfer functions that always revert. Re-run: 17,400 transfer attempts and 17,270 approval attempts in the campaign, invariant 07, and the token-2 test's ABI check.
- ERC-165 answers are right and constant, and each call uses under 30,000 gas. Re-run: invariant 09.
- ERC-5192: `locked()` is true for every minted token, also after expiry. `Locked` is emitted once, at the mint.
- Events: a first purchase emits `Transfer`, `Locked`, `Purchased` in that order; a renewal emits only `Purchased`. `paidWei` is the quote, not what was sent.
- `balanceOf` is 1 one second before expiry and 0 at expiry, and never above 1. `ownerOf`, `tokenOf` and `locked` persist after expiry. Re-run: invariants 03, 06 and 13.
- Token ids wider than 64 bits do not alias real ones. Id 0 is never minted.
- Storage layout: the payout and the token counter share slot 6, and a handover rewrites only the payout half. Re-run: the suite reads the raw slots and compares them with the public views.
- Renewal arithmetic: extension from the later of expiry and now, exactly 10 years allowed, one second over refused, a refused purchase changes nothing. Re-run for the cap: invariant 04.
- `since` is written once at the first purchase, also for a gift, and never changes. Re-run: invariant 05.
- `tokenURI` is valid base64, valid UTF-8 and strict JSON, also for a hostile name with quotes, control characters and markup.
- Buying for the contract itself or for the payout is harmless.
- Harmless quirk: `approve` and `setApprovalForAll` are `pure`, so explorers list them as read functions. Both always revert.

**Deploy**

- The two-step handover: a proposal alone changes nothing, only the nominee can accept and only once, a new proposal replaces the old one, the documented cancellation works, and the zero address and the contract itself are rejected. Re-run: invariant 08 over 17,082 payout changes.
- The documented fork rehearsal with an existing Safe as payout: the record was written before sending, the contract landed at the predicted address, all eight checks passed and the smoke purchase succeeded.
- The documented mainnet dry run with no key works and sends nothing. Re-run for both passes.
- The build is reproducible and identical to the Sepolia rehearsal pass. Re-run.
- Hardhat's fork runs the same execution rules as mainnet today; the fork's deploy gas and the live estimate agree.
- `deploy/config.ts` matches the planned configuration and is pinned by `test/config.test.ts`. Re-run in `yarn test`.
- Every command the docs mention exists, flags pass through Yarn to the script, and a variable on the command line beats the same variable in `.env`.
- Nonce handling: the script pins the nonce, records the predicted address before sending, and checks the chain id. The six deploy-record tests pass. Re-run in `yarn test`.

**Integration**

- The five ABI entries the 5chan purchase branch uses match the compiled contract.
- The real `erc5192-min-balance` voting rule, run against this build on a local chain, scores a valid holder 1 on both read paths and refuses a non-holder without penalty. The holder needed no ETH and sent no transaction.
- Reads pinned to a block use that block's clock: `balanceOf` is 0 before the purchase, 1 until expiry and 0 after.
- `supportsInterface(0xb45a3c0e)` is true and cheap.
- The real posting challenge, with the README's settings, passes while the pass is valid and fails at the first block after expiry.
- `balanceOf` cannot revert for a non-zero address and does not read the feed, so a dead feed stops sales only and cannot break the gates.
- Under the planned settings (30 day vote lifetime, 365 day shortest plan) verifiers cannot disagree about a live vote. By reasoning only.
- A 2% buffer on the quote absorbs a 1.5% move and fails cleanly on 2.5%.
- Nothing in the contract prevents a ban or a rate limit that follows the pass off-chain: the holder address and its token id are permanent identifiers.

## 6. Paid audit: recommendation

**No-go on a full paid audit before deploying. Do not move the 2026-12-31 date for one. Deploy on the evidence in this document, under the conditions below. One of those conditions is a short, fixed-scope review by one independent auditor, bought as early as one can be booked.**

### What is at risk

**In dollars, little, and it is bounded by design.** The contract forwards each payment to the payout in the same transaction and sends the excess back to the payer. It holds no sale money, so there is no balance for anyone to drain. That removes the kind of loss most audits are bought to prevent. What can go wrong in money terms:

- Proceeds go to a wrong payout address. That is an operator mistake at deployment or at a handover, not a contract defect, and runbook step 7 (buy one pass, see it arrive) bounds it at one sale.
- A buyer pays and the pass does not behave as promised. The money is in the payout Safe and can be returned by hand. One purchase is $30 or $60. Ten years, the most an address can hold, cost $210 to $300.
- Passes sell too cheaply, or sales stop. No money leaves anyone. The loss is revenue not collected until a replacement is deployed.

Replacing a contract is cheap. A deployment estimated at 2,365,252 gas, about 0.0004 to 0.0007 ETH at the fees I saw on 2026-12-22. Re-issuing a pass is one purchase of 145,025 gas on the fork test. A purchase paid by the payout itself returns the price to it in the same transaction (scratch test with a plain address as payout, not run with a Safe), so re-issuing costs gas only. Re-issued passes get new ids, a new `since` date and durations in whole plans.

**In reputation, more.** A paid, non-transferable pass that has to be replaced weeks after launch, a directory vote flooded by passes bought for wei, or sales that end for good through a mistake would each be public and tied to two products at their launch. An audit report with a known name on it also has value of its own once other projects are invited to deploy this contract.

### What this review covered, and what it did not

Covered: every line of a 211-line contract by five reviewers from different angles, each finding checked twice and pinned by a test or a command; 100% coverage; 49 fuzz tests at 20,000 runs; 13 invariants over 512 runs of at least 500 random calls; two mutation runs (45 of 45 and 72 of 74 seeded faults detected, with a test added for the 2 survivors); the real Chainlink proxy on a fork; real Safes on a fork; the deploy script end to end on local chains; the compiler's known-bug list; OpenZeppelin's advisories.

Not covered, and it matters:

- **No independent human.** Every reviewer, verifier and test author was an AI agent, and all from one model family. Their blind spots are likely to be shared. Agreement between them is weaker evidence than agreement between unrelated reviewers.
- **No formal verification.** The invariants were tested on random sequences, not proved for all sequences.
- **The tests define "correct".** The suites and invariants are the same reviewers' statement of what the contract should do. A wrong assumption shared by the contract and its tests would pass everything.
- **No static analyser** beyond `forge lint` during the review. Slither and Aderyn were run afterwards, on 2026-12-24, and none of their results was judged a defect ([STATIC-ANALYSIS.md](STATIC-ANALYSIS.md)). Mythril, Halmos, Echidna and Medusa are not installed on the review machine and were not run.
- **One machine and one toolchain** for everything in section 1: macOS 27.0.1 on arm64, Node 26.12.1 (`.nvmrc` asks for 24.24.0), forge 1.10.1, Hardhat 2.29.1. The only other run is the GitHub one named under deploy-13: Ubuntu 22.04, Node 24.24.0, forge 1.11.0.
- **Mocks where the real thing does not exist yet.** The invariant campaign uses a mock feed and mock payouts. Which Safe becomes the payout is the maintainer's decision; the fork rehearsal with the planned one is recorded in `docs/launch-status.md`, not here. A live mainnet deployment and a real Etherscan verification have never been run from this repository.
- **Unknown compiler and library bugs.** The known ones were checked. Bugs nobody has reported yet cannot be.

### What a paid review would add

An independent reader with different blind spots, experience of how similar contracts failed in production, professional tooling, and a report other people can rely on. It would not remove the Chainlink dependency, the fixed prices or the operator risks, and those are most of what this review found: none of the 33 findings is a code defect, 17 are design properties and 16 are tooling or docs. I expect an audit of this contract to confirm the design risks listed here and perhaps add low-severity notes. I cannot know that, which is the reason to buy the small review.

### Cost and lead time

From public price guides read on 2026-12-22. These are not quotes. I contacted no auditor and do not know who is free over the holidays.

- Reviews of contracts up to 500 lines took a median of 2 working days.
- Published ranges for a small, simple contract: $1,000 to $10,000, $5,000 to $25,000 and $8,000 to $24,000. Auditor-week rates run from $10,000 to $40,000.
- Large firms quote $25,000 or more per engineer-week and book 4 to 12 weeks ahead. Rush work adds 20 to 40%. Audit contests start at prize pools of about $20,000.

Nine days remain, across the holidays. A firm audit cannot be booked, done, answered and re-checked in that time. A single independent auditor could read 211 lines in 2 to 3 days if one can start this week.

### Cheaper options

1. **Free static analysers.** Slither and Aderyn on the pinned commit: an hour or two. Expect mostly the by-design patterns `forge lint` already reports. Worth doing because it is evidence from a different tool. Done on 2026-12-24: [STATIC-ANALYSIS.md](STATIC-ANALYSIS.md).
2. **A hosted automated scanner.** Cheap, but it is the same kind of evidence this review already has. If used, pick one that is not built on the same model family.
3. **A short fixed-scope review by one independent auditor.** Scope: `contracts/MintPass.sol` at the pinned commit, the configuration values, and the accepted risks in this document. Two to three days. From the guides above, low thousands of dollars up to about $10,000.
4. **A public review period.** Post the contract and this document and offer a small reward for a valid finding. It costs nothing unless something is found.

### Conditions

Before deploying:

1. Group A of section 2 is done, and what is deployed is the pinned build.
2. Slither and Aderyn have been run on that commit and every result read. Anything that is not one of the by-design patterns stops the deployment until it is understood. **Met on 2026-12-24** for the build that merging pull requests 45, 46 and 48 gives: 75 Slither results and 24 Aderyn instances, each read twice, none judged a defect ([STATIC-ANALYSIS.md](STATIC-ANALYSIS.md)). Runbook step 2, items 3 and 4, confirm that the deploy commit is that build.
3. The README keeps its statement that the contract has had no external audit, and links this document.
4. A replacement plan is written down before the first sale: who decides, how the voting criteria and the posting challenge are pointed at a new contract, and how passes are re-issued from the `Purchased` logs. The voting criteria can combine rules with `any`, so two contracts can count side by side. Whether the posting challenge can list two contracts was not checked.

Then:

5. Book option 3. If an auditor can start and finish before 2026-12-31, do it before deploying. If not, deploy on schedule and have it done in January. If it finds a real defect, use the replacement plan while holders are few.
6. Revisit a full audit when cumulative sales pass about $50,000 or 1,000 holders, or before the README invites other projects to deploy this contract, whichever comes first. The thresholds are a judgement, not a calculation: they are roughly where a replacement stops being a small operation.

## 7. Not verified

- No transaction was sent to any public chain. The live send path and Etherscan verification have never been exercised.
- Which Safe will be the payout was not decided when this was written. Other Safes were used by the reviewers on forks; I did not re-run those. A fork rehearsal with the planned Safe was run separately (`docs/launch-status.md`).
- Rows of section 1 that describe a check instead of giving its exact command are the author's evidence and cannot be re-run from this repository as written: the `cast call` and `cast rpc` rows, the block timestamps, the five-endpoint probe, the Sepolia code comparison, the feed-history recomputation and the compiler-bug recompile. `docs/launch-status.md` repeats the ones that matter for deploying, each with its exact command: the payout Safe, the feed as the deploy script reads it, mainnet block time and how far back public endpoints serve state. The Sepolia code comparison, the feed-history recomputation and the compiler-bug recompile stay the author's evidence only.
- The lens reviewers' and verifiers' scratch tests were not re-run by me. I ran the repository's suites and the commands in section 1.
- integration-2 and integration-3: I read the voting and challenge sources and did not repeat the runs. integration-10 comes from reading the 5chan purchase branch only. The Seedit client was not looked at.
- The feed history was recomputed from the oracle reviewer's saved round data. I did not fetch the rounds again. The feed's 3,600 s heartbeat and 0.5% trigger are as reported by the reviewers from Chainlink's directory.
- How wallets, explorers and marketplaces display a token with no image, no ERC-4906 event and no `totalSupply`.
- Which protocol change makes Sepolia's gas differ, whether mainnet will adopt it and when. The per-transaction gas cap near which the Sepolia estimate sits was not checked by me.
- The gas cost of OpenZeppelin's unused balance slot and the Sepolia purchase estimates are the reviewers' numbers.
- The contents of any `.env` file. None was read.
- The contract on `master`, without `sinceOf`.
- Audit prices and lead times are from public guides, not quotes.
- Everything ran on one machine, on Node 26.12.1 where `.nvmrc` asks for 24.24.0.

## 8. Nearby problems, not fixed

This review changed no test, no contract and no config. Seen along the way:

- `README.md` lines 164 and 165 and `docs/LAUNCH.md` lines 9, 10, 65, 83, 92 and 112 need the corrections named in section 2; `README.md` line 154 was corrected on this branch afterwards. The line numbers are those of `docs/LAUNCH.md` when this was written; since then its status list and its mainnet deploy steps were replaced by pointers to `launch-status.md` and `DEPLOY-RUNBOOK.md`, which removed five of the six. The sixth, on the script refusing a second deploy, was corrected in place (deploy-4).
- `scripts/deploy.ts` would be safer if it printed the commit, a dirty flag and the creation bytecode hash, refused a code-less payout on mainnet, called `quote()` and `sinceOf` in its checks, and failed on an underfunded deployer before writing the record. The manual steps in section 2 cover each of these until then.
- The test workflow is merged into this branch but is still its own pull request against `master`, and it does not run `yarn check:bytecode`.
- With forge 1.10.1 a failed handler check in the invariant campaign is reported as `failed to set up invariant testing environment: call reverted` on `invariant_01`, with zero runs. It is a contract finding, not a broken environment; the README says where the reason is printed.
- `yarn coverage` runs `test/MintPass.test.ts` only, so the findings tests are not part of the coverage figure.
- `forge` is not pinned by Yarn. The suite was written and run against forge 1.10.1.
- `.nvmrc` pins Node 24.24.0; this machine ran 26.12.1.
- The comment at `MintPass.sol` lines 65-66 overstates what `MAX_PREPAID` limits. Nothing is deployed yet, so this is a choice: correct the comment before deploying, which changes the metadata hash and therefore the pinned creation hash and every init code hash and needs the suites run again, or leave the reviewed source untouched and correct the README only. This review recommends the second: the reviewed bytes stay the deployed bytes.
