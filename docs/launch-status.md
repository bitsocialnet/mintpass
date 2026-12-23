# Launch status: 5chan Pass and Seedit Gold on mainnet

The single status table for the 2026-12-31 launch. One row per claim, one command that proves it. A row says `pass` only if that command was run on the stated commit in the working session of 2026-12-22 and 2026-12-23 and printed the stated result. `waiting` means the command cannot pass before a deploy or a merge that is the maintainers' to do. Nothing here was deployed, merged or sent to a public chain.

How to re-run a row: check out the pull request named in its section (`gh pr checkout <number>` in a clone of that repository), install with `yarn install --immutable` (the two libraries use `npm ci`), and run the command from the repository root. Read-only chain commands use `$RPC`, any mainnet endpoint that serves old state, and `$SAFE`, the planned payout (see [DEPLOY-RUNBOOK.md](DEPLOY-RUNBOOK.md), step 2). Copy commands from the rendered page: in the raw file a pipe inside a table is written `\|`.

## MintPass contract (`bitsocialnet/mintpass`, pull request 48)

Rows M1 to M3, M5 to M7 and M11 to M14 ran at `ccae2f1`, M4 at `a221931`, M8 at `301f899`, M15 at `2bfb780` with the patch file as it is committed. The commits after `ccae2f1` change only `docs/`, `README.md`, `scripts/launch/` and the script that prints the fuzz summary (`scripts/fuzz-summary.mjs`, which only M4 runs): `git diff --stat ccae2f1 HEAD -- . ':!docs' ':!scripts/launch' ':!README.md' ':!scripts/fuzz-summary.mjs'` prints nothing. Node 26.12.1, forge 1.10.1.

| # | Claim | Command | Result | Status |
| --- | --- | --- | --- | --- |
| M1 | Unit tests pass | `yarn test` | 91 passing, 5 pending (the fork tests) | pass |
| M2 | Types check | `yarn typecheck` | exit 0 | pass |
| M3 | The contract is fully covered | `yarn coverage` | 72 passing; `MintPass.sol` 100% statements, branches, functions and lines | pass |
| M4 | Fuzz tests and the 13 invariants hold | `yarn test:fuzz` | 77 tests passed, 0 failed; `invariants (runs: 512, calls: 256000, reverts: 0)`; `ok: all 512 full runs sold, renewed, expired and rotated; every counter above is non-zero` | pass |
| M5 | Foundry tests the bytecode Hardhat deploys | `yarn check:bytecode` | `code identical, same compiler` for the deployed and the creation bytecode | pass |
| M6 | The contract works against the real Chainlink feed on a fork | `yarn test:fork` | 5 passing; first mint 145,025 gas, renewal 76,348 gas against the real feed | pass |
| M7 | The build is the reviewed one | `yarn hardhat compile --force && node -e 'const {ethers}=require("ethers");const a=require("./artifacts/contracts/MintPass.sol/MintPass.json");console.log((a.deployedBytecode.length-2)/2,(a.bytecode.length-2)/2,ethers.keccak256(a.bytecode))'` | `9787 11618 0x1b7253d8fca67ea602291d74464959b477bf41ab015756da763bf68ae29a1ee7` | pass |
| M8 | Contract, config, deploy script and build settings are unchanged since the reviewed commit | `git diff --stat 38181a4 HEAD -- contracts deploy scripts/deploy.ts scripts/deploy-record.ts hardhat.config.ts` | prints nothing | pass |
| M9 | The test workflow passes on GitHub, Foundry suite included | `gh pr checks 48 --repo bitsocialnet/mintpass` | at `301f899`: `Contract tests` pass (5m55s), `Mainnet fork tests` pass, `review` pass, `Vercel` pass, CodeRabbit skipped. The commits after `301f899` change only this file and the runbook | pass |
| M10 | The planned payout is a Safe on mainnet with the expected threshold | `cast code $SAFE --rpc-url $RPC \| cut -c1-12; cast call $SAFE 'VERSION()(string)' --rpc-url $RPC; cast call $SAFE 'getThreshold()(uint256)' --rpc-url $RPC; cast call $SAFE 'getOwners()(address[])' --rpc-url $RPC \| tr ',' '\n' \| wc -l` | `0x6080604052`, `"1.5.0"`, `4`, `5` (read 2026-12-22 21:18 UTC) | pass |
| M11 | 5chan Pass deploys on a local fork with the planned payout, passes its checks and sells one pass | `env -u DEPLOYER_PRIVATE_KEY DOTENV_CONFIG_PATH=/dev/null FORK_URL=$RPC DEPLOYMENT=5chan-pass PAYOUT_ADDRESS=$SAFE DRY_RUN=0 yarn deploy:fork` | `mode LIVE`, `chainId 31337`, 8 `check ... ok` lines, `smoke purchase ... gas 151345, balanceOf(holder) = 1`, init code hash `0xe2d916b857c1930b4625d5ea82b6a6b002c210f8de3aa0e8b9c7c0c1ce09e844` | pass |
| M12 | Seedit Gold does the same | `env -u DEPLOYER_PRIVATE_KEY DOTENV_CONFIG_PATH=/dev/null FORK_URL=$RPC DEPLOYMENT=seedit-gold PAYOUT_ADDRESS=$SAFE DRY_RUN=0 yarn deploy:fork` | the same lines, init code hash `0x7e00f57054d504456cb41938fd2fe5380811104400b4634d48092eda4429c9ab` | pass |
| M13 | The mainnet dry run of 5chan Pass prints the intended values and sends nothing | `env -u DEPLOYER_PRIVATE_KEY DOTENV_CONFIG_PATH=/dev/null MAINNET_RPC_URL=$RPC DEPLOYMENT=5chan-pass PAYOUT_ADDRESS=$SAFE DRY_RUN=1 yarn deploy --network mainnet` | `mode DRY RUN (nothing will be sent)`, `mainnet chainId 1`, `"5chan Pass" (5PASS)`, payout `a contract`, feed `"ETH / USD", 8 decimals`, `max 7200s`, $30.00 and $60.00, `deploy gas 2365252`, the init code hash of M11 | pass |
| M14 | The mainnet dry run of Seedit Gold does the same | `env -u DEPLOYER_PRIVATE_KEY DOTENV_CONFIG_PATH=/dev/null MAINNET_RPC_URL=$RPC DEPLOYMENT=seedit-gold PAYOUT_ADDRESS=$SAFE DRY_RUN=1 yarn deploy --network mainnet` | the same with `"Seedit Gold" (SGOLD)`, `deploy gas 2365264`, the init code hash of M12 | pass |
| M15 | The optional 25-hour staleness patch applies and every suite passes with it | `git apply scripts/launch/max-staleness-25h.patch && yarn test && yarn typecheck && yarn coverage && yarn test:fuzz; git apply -R scripts/launch/max-staleness-25h.patch` | patch applies; 91 passing; exit 0; 100%; 77 passed. With it the dry runs of M13 and M14 print `max 90000s` and init code hashes `0x90406855a58addb8eec21d07c310681a6525592d5c4e902ff036504a924aeebd` and `0xe6a06b3fc4dd161fe928062aec0b9b18206398839fdd75c7d1edc2d330381869` | pass |
| M16 | The pull request that records the deployments is a draft with placeholders | `gh pr view 47 --repo bitsocialnet/mintpass --json isDraft,state` | `{"isDraft":true,"state":"OPEN"}` | pass |

## Voting criteria and RPC depth

| # | Claim | Command | Result | Status |
| --- | --- | --- | --- | --- |
| V1 | On mainnet 300 blocks are about an hour and 720 buckets about 30 days | `H=$(cast block-number --rpc-url $RPC); T1=$(cast block $H -f timestamp --rpc-url $RPC); T0=$(cast block $((H-216000)) -f timestamp --rpc-url $RPC); echo "scale=3; ($T1-$T0)/216000; ($T1-$T0)/720; ($T1-$T0)/86400" \| bc` | `12.040` s a block, `3612.0` s for 300 blocks, `30.10` days for 720 buckets (head 26,688,578) | pass |
| V2 | The 5chan mainnet manifest (`bitsocialnet/lists` draft 16) derives one contest per board on chain 1 with those values | `node scripts/launch/derive-criteria.mjs <5chan checkout>/node_modules/@bitsocial/pubsub-voting/dist/index.js <lists checkout of draft 16>/5chan-directory-criteria.jsonc '^5chan-dir-(.+)-vote-(?:test-)?\d+$'` | 65 contests, 65 unique ids, none off pattern, chain `[1]`, `[300]`, `[720]`, one gate (the zero-address placeholder), exit 0 | pass (placeholder address) |
| V3 | The Seedit mainnet manifest (`bitsocialnet/lists` draft 17) derives one contest per directory on chain 1 with those values | `node scripts/launch/derive-criteria.mjs <seedit checkout of pull request 953>/node_modules/@bitsocial/pubsub-voting/dist/index.js <lists checkout of draft 17>/seedit-directory-criteria.jsonc '^seedit-dir-(.+)-vote-(?:test-)?\d+$'` | 11 contests, 11 unique ids, none off pattern, chain `[1]`, `[300]`, `[720]`, one gate (the zero-address placeholder), exit 0 | pass (placeholder address) |
| V4 | Public mainnet endpoints serve state as old as a vote can pin (216,300 blocks) | `H=$(cast block-number --rpc-url $RPC); for u in https://mainnet.gateway.tenderly.co https://eth-mainnet.public.blastapi.io https://rpc.mevblocker.io https://eth.drpc.org https://1rpc.io/eth https://ethereum-rpc.publicnode.com; do cast call 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2 'balanceOf(address)(uint256)' $SAFE --block $((H-216300)) --rpc-url $u; done` | the first four answered `0` (head 26,689,118); 1rpc.io refused (its usage limit in this run, `historical state ... is not available` in an earlier one); publicnode refused (403, archive requests need a token) | pass for 4 of 6 |

## Posting challenge (`bitsocialnet/evm-contract-challenge`, draft 23 at `55af733`)

| # | Claim | Command | Result | Status |
| --- | --- | --- | --- | --- |
| C1 | With the documented settings a valid pass is accepted and an expired one is not, against the compiled MintPass on a local chain | `MINTPASS_ARTIFACTS_DIR=<mintpass checkout>/artifacts npx vitest run test/mintpass-anvil.test.ts` | 1 passed | pass |
| C2 | The library's own suite still passes | `npx vitest run` | 137 passed, 7 skipped | pass |

## 5chan (`bitsocialnet/5chan`)

Pull request 1381 is the purchase page. Drafts 1382 (the pass on sale) and 1383 (votes on mainnet) are stacked on it and hold the zero address as a placeholder. Commands run on Node 26.12.1.

| # | Claim | Command | Result | Status |
| --- | --- | --- | --- | --- |
| F1 | The purchase branch type-checks (1381 at `8599d9fd5`) | `corepack yarn type-check` | exit 0 | pass |
| F2 | Its unit suite passes | `corepack yarn exec vitest run --maxWorkers=4` | 295 files, 3,472 tests passed | pass |
| F3 | GitHub's checks pass on 1381 | `gh pr checks 1381 --repo bitsocialnet/5chan` | 15 pass, 5 skipped (CodeRabbit, Publish Badges, the two macOS packages and the Windows package), none failing | pass |
| F4 | On draft 1382 (`96290088e`) the only failing test is the placeholder guard | `corepack yarn exec vitest run --maxWorkers=4` | 3,473 passed, 1 failed: `DEFAULT_PASS_DEPLOYMENT_ID > is the deployed 5chan Pass, not the zero-address placeholder` | waiting: fails on purpose until the address is set (runbook step 9.2) |
| F5 | On draft 1383 (`028b8dbac`) the only failing test is the same guard | `corepack yarn exec vitest run --maxWorkers=4` | 3,476 passed, 1 failed: the same test. In a fresh clone the build passes and the startup sizes equal the ceilings of 1382 (2,104,465 bytes on a board, 1,361,823 on home) | waiting: the same |
| F6 | The manifest 5chan bundles on draft 1383 is the one of `lists` draft 16, byte for byte | `cmp src/data/5chan-directory-criteria.jsonc <lists checkout of draft 16>/5chan-directory-criteria.jsonc` | no output, exit 0 | pass |
| F7 | The merge of runbook step 9.6 keeps the deployed address and leaves only the intended files | in a fresh clone of `bitsocialnet/5chan`: `git fetch -q origin pull/1381/head:pr1381 pull/1382/head:pr1382 pull/1383/head:pr1383 && git switch -qc purchase pr1381 && git merge -q --no-edit pr1382 && git switch -qc sim-master origin/master && git merge -q --squash purchase && sed -i '' 's/0x0\{40\}/0x1111111111111111111111111111111111111111/' src/lib/pass-deployment-id.ts && git commit -qam squash && git switch -qc votes pr1383 && git merge -q --no-edit -X theirs sim-master && git diff --stat sim-master votes && grep -c 0x1111111111111111111111111111111111111111 src/lib/pass-deployment-id.ts` | `9 files changed` (the manifest, `faq.tsx`, `src/lib/directory-vote-contest-id.ts`, `README.md`, `public/llms-full.txt`, four test files), then `1`: the dummy address is kept (heads `8599d9fd5`, `96290088e`, `028b8dbac`) | pass |

## Seedit (`bitsocialnet/seedit`)

Pull request 952 is the Gold purchase page and 953 directory voting, built on 952. Drafts 954 (Gold on sale, on 952) and 955 (votes on mainnet, on 953) hold the zero address as a placeholder. Seedit's suite needs Node 22 (the repository pins 22.24.0; these rows ran on 22.23.4) and its own test script: `yarn exec vitest run` without `--passWithNoTests` reports one file of another test runner as failed.

| # | Claim | Command | Result | Status |
| --- | --- | --- | --- | --- |
| S1 | The Gold branch type-checks (952 at `84e1e2c9`) | `corepack yarn type-check` | exit 0 | pass |
| S2 | Its unit suite passes | `corepack yarn test run` | 229 files passed, 1 skipped; 2,025 tests passed, 8 skipped | pass |
| S3 | GitHub's checks pass on 952 | `gh pr checks 952 --repo bitsocialnet/seedit` | at `84e1e2c9`: 9 pass, CodeRabbit skipped, and `Test Mac (Apple Silicon)` shown as failed: GitHub cancelled it without running a step (`The job was not acquired by Runner of type hosted even after multiple attempts`). It was re-run once and was still queued when this row was written | pass for 9 of 10; one job has not run |
| S4 | The voting branch type-checks (953 at `a6a2f252`, with 952 merged in) | `corepack yarn type-check` | exit 0 | pass |
| S5 | Its unit suite passes | `corepack yarn test run` | 245 files passed, 1 skipped; 2,161 tests passed, 8 skipped | pass |
| S6 | On draft 954 (`58ae0d9c`) the only failing test is the placeholder guard | `corepack yarn test run` | 2,023 passed, 8 skipped, 1 failed: `DEFAULT_GOLD_DEPLOYMENT_ID > is the deployed Seedit Gold contract, not the zero-address placeholder` (run by the agent that made the head and again by its reviewer) | waiting: fails on purpose until the address is set (runbook step 9.8) |
| S7 | On draft 955 (`f37d87be`) the only failing test is the placeholder guard of the bundled manifest | `corepack yarn test run` | 2,198 passed, 9 skipped, 1 failed: `the gate of the bundled vote manifest > is one deployed contract on Ethereum mainnet, not the zero-address placeholder` | waiting: the same |
| S8 | The manifest Seedit bundles on draft 955 is the one of `lists` draft 17, byte for byte | `cmp src/data/seedit-directory-criteria.jsonc <lists checkout of draft 17>/seedit-directory-criteria.jsonc` | no output, exit 0 | pass |
| S9 | The four pull requests merge in the runbook's order with a dummy address, and the full suite then passes | in a fresh clone of `bitsocialnet/seedit`: `git fetch -q origin pull/952/head:p952 pull/953/head:p953 pull/954/head:p954 pull/955/head:p955 && git switch -qc sim origin/master && git merge -q --no-edit p952 && git merge -q --no-edit p954 && sed -i '' 's/0x0\{40\}/0x2222222222222222222222222222222222222222/' src/lib/gold-deployment-id.ts && git commit -qam address && git merge -q --no-edit p953 && git merge -q --no-edit p955 && sed -i '' 's/0x0\{40\}/0x2222222222222222222222222222222222222222/' src/data/seedit-directory-criteria.jsonc && git commit -qam manifest && corepack yarn install --immutable && corepack yarn test run` | no conflict; 247 files passed, 1 skipped; 2,200 tests passed, 8 skipped (heads `84e1e2c9`, `58ae0d9c`, `a6a2f252`, `f37d87be`) | pass |

## Drafts that wait for the deploy

| # | Claim | Command | Result | Status |
| --- | --- | --- | --- | --- |
| W1 | Every pull request that carries a placeholder address is a draft, open, without auto-merge | `for p in mintpass/47 lists/16 lists/17 evm-contract-challenge/23 5chan/1382 5chan/1383 seedit/954 seedit/955; do gh pr view ${p#*/} --repo bitsocialnet/${p%/*} --json isDraft,state,autoMergeRequest --jq '[.isDraft,.state,.autoMergeRequest]\|@csv'; done` | `true,"OPEN",` eight times | pass |
| W2 | Nothing of this work is merged | `for p in mintpass/45 mintpass/46 mintpass/48 5chan/1381 seedit/952 seedit/953 pubsub-voting/92; do gh pr view ${p#*/} --repo bitsocialnet/${p%/*} --json state --jq .state; done` | `OPEN` seven times | pass |

## After the deploy

These rows are for the maintainer to fill in. Each command is in [DEPLOY-RUNBOOK.md](DEPLOY-RUNBOOK.md).

| # | Claim | Command | Status |
| --- | --- | --- | --- |
| D1 | The deploy transaction of each pass carried the reviewed bytes | runbook step 6.1 | waiting |
| D2 | Each contract reports the intended values, answers `sinceOf` and quotes both plans | runbook step 6.2 | waiting |
| D3 | Both contracts are verified on Etherscan | runbook step 6.3 | waiting |
| D4 | One real pass of each kind was bought and the payout received exactly its price | runbook step 7 | waiting |
| D5 | The deployment records and addresses are on `master` | runbook step 8 | waiting |
| D6 | Apps, manifests, seeders and boards point at the new contracts | runbook step 9 | waiting |

## Not verified

- No transaction was sent to a public chain. The deploy, the Etherscan verification and a purchase with a real wallet are rows D1 to D4. The verify command has never run against the real Etherscan API from this repository.
- Both purchase pages ran in Chrome against a local chain with a stand-in injected wallet. They never ran with a wallet extension, a mobile wallet or a public chain, and not in Firefox or WebKit. What they show in the Electron and Android apps, which have no browser wallet, was not run.
- No vote was cast on a mainnet contest: the gate is a placeholder until the deploy. On Seedit no vote was cast at all; its voting was checked by unit tests and by loading the pages.
- The seeders were not inspected or changed. Whether anything seeds the new contests shows only after runbook steps 9.4 and 9.8. What the runbook says about seeder settings comes from the `bitsocial-seeder` source at 0.10.26, not from a running seeder.
- The payout Safe: the fork rehearsal shows that it accepts the ETH of a purchase. Who holds its owner keys and a handover of the payout role from the Safe were not checked. The Safe as payer of a re-issued pass was run once by a reviewing agent on a fork, not as a row here.
- Slither and Aderyn were not run, because neither is installed and installing them was not authorized, and there was no external audit. The runbook has no tested command for them. Section 6 of [DEPLOYER-REVIEW.md](DEPLOYER-REVIEW.md) has the recommendation.
- After the fixes and deletions of 2026-12-23 neither app was opened in a browser again. They were checked by unit and component tests, Seedit's purchase also by its test against the compiled contract on a local chain, and the 5chan pages after the off-sale deletion by comparing rendered HTML. Public nodes that lag or disagree were simulated with stand-in clients, never observed.
- GitHub's build and test workflows do not run on a pull request whose base is not `master`: 5chan 1382 and 1383, Seedit 953, 954 and 955. Their rows above are local runs.
- The translations added to 35 locales in each app were not read by native speakers.
- The script that generated the 5chan test manifest, and the copy a separate voting site may hold, were not available, so neither was compared with the mainnet draft.
- Seedit's notice for accounts on the older built-in wallet was checked with a new account whose stored record was edited, not with a genuinely old account.
- C1 and C2 ran with `node_modules` copied from other local checkouts of the two libraries, not from a fresh install.
- What review bots reported and nobody reproduced is listed under "Nearby problems".

## Nearby problems, not fixed

Seen while doing this work and left alone on purpose. Each needs its own change. "Reported, not reproduced" means a review bot or an agent described it and nobody ran it.

### mintpass

- `docs/LAUNCH.md`: its mainnet deploy steps (section 3) and three of its after-deployment items were replaced by pointers to the runbook in pull request 48; the old dry-run command had no `DRY_RUN=1` and the old deploy command put the key on the command line. Section 1 (creating the Safe) and section 2 (the Sepolia rehearsal) stay: the runbook does not cover them.
- `README.md`: line 164 says a payout that cannot be paid blocks sales "until it hands the role over", which is only true if it can still call `proposePayout`; line 165 reads as if `MAX_PREPAID` limits a feed error in total, while it limits it per address; line 47 should say a ballot must name a block at which the pass was valid.
- `contracts/MintPass.sol`: the comment on `MAX_PREPAID` describes the limit loosely (review note in DEPLOYER-REVIEW.md). Changing a comment changes the pinned build hash, so it was left.
- `docs/TOR-AND-XMR.md` line 9 says "not deployed yet".
- `scripts/deploy.ts` prints no commit, accepts a payout address with no code and a lowercase mistyped one, does not call `quote()` or `sinceOf` in its post-deploy checks, and on an underfunded deployer only prints a warning, then writes the record and sends anyway. The runbook covers each by hand.
- `yarn coverage` runs `test/MintPass.test.ts` only. `forge` is not pinned by the repository: the test workflow installs the current stable release (1.11.0 on 2026-12-22), while the suite was written against 1.10.1. `forge-std` is pinned by tag in `package.json` and by commit only in `yarn.lock`. `.nvmrc` pins Node 24.24.0; the review machine ran 26.12.1.
- The test workflow does not run `yarn check:bytecode`. The scripts that produced the mutation results of the review are not in the repository.
- `test/foundry/Findings.t.sol` does not pass `forge fmt --check` at lines 161 and 162.
- `scripts/fuzz-summary.mjs` has no test of its own. It used to drop every repeated summary line, so two runs with equal counters counted as one; since `a221931` it drops only the last line, and only when that line repeats an earlier one, which is the line forge writes again at the end. That was checked by hand on a real summary file with one line doubled (old script 512 runs, new script 513), not by a test in the repository. If a forge release stops writing the repeat and the last run happens to equal an earlier one, one run would go uncounted.
- `web/src/components/Deploy.tsx` line 42 shows the deployer key on the command line; the website is a separate piece of work. `test/foundry/MintPass.invariant.t.sol` line 361 says the summary file has one line per run, while forge writes the last one twice.
- A checkout used for rehearsals keeps untracked `deployments/` records and may keep an `.env` with a rehearsal key and `DRY_RUN=0`. Deploy from a clean clone, as the runbook says.

### Voting (`bitsocialnet/lists`, `pubsub-voting`, seeders)

- The 5chan mainnet manifest was produced by editing the test manifest, not by the generator script, which is not in a repository on this machine. The generator and the separate voting site need the same three values (chain 1, 300 blocks per bucket, 720 buckets) or they will publish other topics.
- The drafts `lists` 16 and 17 both use the zero address as their placeholder in `README.md`. Replace it on each branch before combining them, or one `sed` writes one contract into both lines.
- `pubsub-voting`: `src/crdt/amplification.test.ts` still uses 1,800 blocks per bucket; the docs say 63 contests where the manifest has 65; `examples/5chan.ts` does not run; the `/q/` gate text in the docs is out of date. The description of the docs draft lists these, except the `/q/` text.
- Seeders are not covered by a pull request here (`bitsocial-seeder` is outside this run's repositories). They need v0.10.18 or later, a mainnet RPC list that serves state 216,300 blocks back (three of the six built-in mainnet endpoints refused it on 2026-12-22), and the Seedit manifest as a second source: by default they read only the 5chan manifest. Their health check only reads the chain head, so a pruned endpoint looks healthy. Of the two mainnet endpoints in the README sample configuration, publicnode refuses old state and drpc serves it but limits the rate. A source URL that answers 404 does not stop a seeder: it logs `failed loading votes manifest source` and keeps the other sources.
- 5chan releases v0.10.0 to v0.12.0 bundle `pubsub-voting` 0.7.8, whose head cache of 30 blocks is 6 minutes on mainnet, longer than the 2-minute grace for a fresh ballot. Users on those releases may see their own new vote rejected until they update. Released clients also keep the old order of voting RPC endpoints until they update.
- Withdrawing a vote cast in an earlier hour and voting again within the same one-hour bucket loses the new vote about half the time until its next refresh, while the page shows it as counted: both ballots carry the same block number and the library keeps the one with the lower CID. A reviewer reproduced it on Seedit 953 in a scratch test; 5chan has the same code on `master`.
- Public mainnet RPC endpoints differ in how far back they serve state: one refused state 300 blocks old in two of three sessions, one rate-limits after a handful of calls, one refuses every non-recent block without a key.

### evm-contract-challenge

- With the pass-or-captcha settings an author whose wallet entry is invalid is accepted after solving the captcha, because `exclude` also waives that rejection. The README draft says so.
- The error text of an RPC failure is long and internal. An older open pull request conflicts with `master`. Some README examples use `>` where `>0` is meant. The release workflow was not looked at.

### 5chan

- Votes do not yet decide the `/x/` slot or the homepage (item F013 of the voting feature list is pending); the directory page does order by votes. With zero votes, the tie-break drops the manual scores of `/biz/`, `/pol/` and `/t/`. One vote puts a submitted board above every listed board that has no votes. The board header and banner texts still speak of the highest-scoring board.
- Payments on 1381, after the fixes of 2026-12-23 (`d92c5bbca`, `142465473`, `217d33fa3`, `87b80c70d`, `12cdc6885`, `a9466d84f`, `8599d9fd5`). A payment the node reports as pending or included, or whose lookup fails, can no longer be given up on and paid twice. Left:
  - A payment the node says it does not know (replaced in the wallet, dropped, or sent through a private relay) is judged by the pass expiry alone, so another payment's later expiry can settle it and it can be given up on. Telling those apart needs the payer and nonce stored with the record. So a payment sped up in the wallet whose replacement was just mined, read from a node one block behind, can still be given up on and paid again. The client asks several public nodes in turn; when the first fails and the next does not know the transaction, the answer counts as unknown (both run by reviewers with stand-in nodes).
  - While a payment sits in the mempool or its lookup keeps failing, the buyer cannot give it up. They cancel it in the wallet or wait.
  - The page checks that it can store a payment before it asks the wallet, but reserves nothing: if the browser's storage fills while the wallet window is open, the sent payment is not recorded and after a reload the page allows another one (thread 5018174174, open, with the bot's follow-up).
  - Two tabs that both ask the wallet before either has recorded a payment can both pay, and between reading a record and writing the given-up mark another tab can store a newer payment (thread 5023833942, open). A given-up record that stays stored can make a later Buy report "Payment confirmed" without asking the wallet, after the same pass was extended from another device; no money is taken (thread 5023986403, open). Payment records written by an earlier revision of this branch are not recognised; no release ever wrote them (thread 5023833964, open).
  - The client keeps the latest expiry it has seen in memory (`b934350c1`, `c392bde5b`), so after a reload or in another tab a renewal sent within seconds of a confirmed purchase can still be reported as paid while pending (reproduced by a reviewer in a scratch test).
  - A stale or invalid price feed hides the "valid until" line of a pass the holder already has, because prices and expiry are read together (read, not run).
- Accounts and logins on 1381. Left, each read in the code or reported by a review bot, none run here: a purchase result is not scoped to the account that started it, and switching saved accounts while `#/pass` is open shows the new account the previous account's recovery controls (thread 5017682633, open); a first purchase can restore the pass authorization after a logout, an older purchase can replace a newer login, and after a logout during a renewal the page says the pass is active; holders who authorized with an outside wallet have no way to authorize a new device, because the signature form is gone; an account backup carries the pass wallet but not the Token and PIN, so directory votes on the new device are not eligible until the buyer enters them (thread 5032470758, open).
- Votes on 1381. Logging in with a Token and PIN moves the vote controls and the hourly refresh to that wallet and leaves the built-in wallet's standing votes behind; a refresh or a vote already under way keeps the Token and PIN signer after a logout in another tab; authorizing an expired pass stops an eligible built-in wallet from voting. All read in the code, not run.
- With a deployment set, the post form asks a public RPC endpoint whether the poster's built-in wallet holds a pass, so that endpoint sees the wallet address of every poster.
- When a payment is found included under its own hash, the page reports it without that hash, so the confirmation has no transaction link; the comment above `settleLandedPayment` in `src/hooks/use-pass-purchase.ts` still describes the check before `8599d9fd5`.
- `use-posting-pass.ts` and `use-pass-expiry.ts` do not update when a pass expires while the page is open (threads 5017682617 and 5017682652, open). `/pass/auth` reports a stored code as authorized when the expiry read fails.
- The three hooks that read the contract do so in an effect, where the repository's rules ask for Bitsocial hooks as the data layer; no such hook covers a contract (threads 5018080973, 5025478462 and 5025478868, open). The pass pages use a few literal colours where `DESIGN.md` asks for theme variables; the variable the bot names exists in only some themes (thread 5032471192, open). With a malformed `VITE_PASS_DEPLOYMENT` the FAQ says "on sale now" while `#/pass` shows no purchase box (thread 5024673912, open; draft 1382 removes the off-sale texts).
- Review threads on 1381: 21 are resolved, after a fix and a reply that names the commit, or by the bot that opened them; the 13 named above stay open without a reply, each for the reason given.
- On `master`, outside these pull requests: a directory vote is lost when the user leaves the page while it is being signed. It was reproduced and fixed on Seedit 953 (`ede54f48`); 5chan has the same tally code (read, not run).
- `src/lib/pass-contract.ts` lists `eth.drpc.org` first and `1rpc.io` third for the purchase page, and `electron/pkc-rpc-options.js` lists `1rpc.io` and publicnode. They only read the head, so this is about reliability, not correctness.
- `scripts/sync-directories.js` only warns when the manifest download fails, so a build can ship the old bundled copy without an error.
- Draft 1382 deletes the site without a pass on sale (`1b05dec17`, `f4143c5db`): the off-sale wording on `#/pass`, two FAQ answers, the "not on sale yet" login state and 13 strings in 35 languages. After it merges, a blank `VITE_PASS_DEPLOYMENT` no longer takes the pass off sale: the pages keep the on-sale wording and only the purchase box is missing. Reverting the merge brings the off-sale site back. A comment and a test name in `src/lib/pass-contract.ts` and its test still say that an unusable value "leaves the pass off sale". The deletion was checked by component tests and by comparing rendered HTML, not in a browser.
- After a squash merge of 1381, `git merge -X ours origin/master` on 1382 merges without a conflict but brings the off-sale FAQ code back. The runbook's step 9.2 uses another form, rehearsed in a fresh clone: its result equals 1382 with the address set.
- The Vercel preview of draft 1382 shows the pass as on sale with the placeholder address; it cannot load prices.
- The four question headings on `#/pass` keep the future tense after launch ("What will it do?"). `src/views/faq/faq.module.css` does not pass `oxfmt --check`. React Doctor reports complexity warnings in the purchase components.
- The purchase worktree's ignored `.env.local` sets `VITE_PASS_DEPLOYMENT`, so `yarn agent:verify` fails its startup size check there until the file is moved aside.

### Seedit

- Accounts on the older built-in wallet cannot buy Gold. Pull request 952 takes no payment from them, because restoring such an account on another device gives it another address and Gold cannot be moved. The three ways to serve them are in its description. A signed-out guest on that wallet first reads "Log in or sign up to buy it".
- No community accepts Gold for posting until its owner sets the challenge up (runbook step 9.7). The Gold page says so.
- Payments on 952, after the fixes of 2026-12-23 (`5d2e11e5`, `94776976`, `84e1e2c9`, `fa8227ec`, `63952b3f`, `ae9b77ee`). A payment the node reports as pending or included, or whose lookup fails, can no longer be given up on and paid twice. Left:
  - A payment the node says it does not know (replaced in the wallet, dropped, or sent through a private relay) is judged by the Gold's expiry alone, so another payment's later expiry can settle it and it can be given up on. Telling those apart needs the payer and nonce stored with the record. The client asks several public nodes in turn; when the first fails and the next does not know the transaction, the answer counts as unknown (run by a reviewer on 5chan's same code with stand-in nodes).
  - While a payment sits in the mempool or its lookup keeps failing, the buyer cannot give it up and the page shows no reason. They cancel it in the wallet or wait.
  - A payment the browser refused to store is kept in memory only, so a reload of that tab forgets it. When such a payment settles beside another tab's given-up record of a payment that was really dropped, the next click on Buy reports the purchase without asking the wallet and the click after that pays; no money is taken (run by a reviewer in a scratch test). Two tabs that both ask the wallet before either has recorded a payment can both pay, and between reading a record and removing it another tab can store a newer one (thread 5023538897, open).
  - After a full reload or in another tab the page has only the chain read, so the false "confirmed" for a renewal sent within seconds of a purchase, fixed in `1b8a0d05`, `c1365ef2` and `47edff1b` for a page that stays open, can still happen there (read, not run).
  - A payment confirmed only after the term it bought has run out shows Gold as active with a past date (thread 5023423501, open). A stale or invalid price feed hides the "valid until" line of Gold the holder already has, because prices and expiry are read together (thread 5032261362, open; 5chan has the same shape).
  - The contract is read in an effect, where the repository's rules ask for Bitsocial hooks as the data layer; no such hook covers a contract (thread 5017998498, open).
  - Review threads on 952: 16 were answered and resolved after a fix; the four named above stay open without a reply, each for the reason given.
- Directory voting (953), after the fixes of 2026-12-23 (`ede54f48`, `307ac6cc`, `de3a2a0f`; every review thread on 953 is resolved). Left: a vote that starts publishing while no directory page is open stays joined to its topic until the tab closes (the vote is still sent and stored); there is a short window between the account check and the signature; after an account switch the new account's vote buttons stay disabled until the old account's pending check ends; rows are keyed and compared by address where the vote uses the public key, so after a `.bso` name moves to a new key a page can show two rows with that name, both marked as leading (reproduced by a reviewer in a scratch test); a failed lazy load of `DirectoryBlockReconciler` is not handled; `processImportedAccount` is used only by its test; the description of the bundled test manifest contradicts `docs/architecture/directory-routes.md`; two identical `asError` helpers; in `src/hooks/use-directory-vote.ts` the description of `toggleVote` is split into two comment blocks, so editors show only the second.
- Draft 954 deletes the off-sale version of the Gold pages (`58ae0d9c`). After it merges, a blank `VITE_GOLD_DEPLOYMENT` no longer takes Gold off sale: the page stays and the box says that prices could not be loaded. Reverting the merge brings the off-sale page back. A comment and a test name in `src/lib/gold-contract.ts` and its test still say that an unusable value "leaves gold off sale".
- Draft 955 carried a copy of 954's FAQ wording commit, which conflicted with 954 after that deletion. The copy was reverted (`e480cd01`), so 955 must merge after 954, as the runbook has it; merged without 954, the Gold FAQ keeps the sentence that directory pages "decide Seedit's default community list".
- `directory_winner_explanation` is English in the other 34 languages; so is `directory_vote_explanation` until draft 955, which translates it. The Gold FAQ is hard-coded in English. The purchase page does not say that a payment cannot be refunded.
- The startup size is exactly at its ceiling on 952, 953 and 954. Draft 955 raises the ceiling by 211 bytes in its own commit.
- The endpoint list for votes on 953 has `eth.drpc.org` first and contains `1rpc.io`; draft 955 replaces it with four endpoints measured on 2026-12-22. The list for the test network still contains both, and `electron/pkc-rpc-options.js` has its own list of Ethereum endpoints, which was not checked.
- `VITE_GOLD_DEPLOYMENT` in a production build would sell another contract and no test fails; the same holds for `VITE_PASS_DEPLOYMENT` on 5chan. The runbook checks the published page instead.
- `scripts/sync-directories.js` only warns when a download fails and keeps the old file.
- Squash-merging one pull request of the Seedit stack makes the next one conflict with `master`. The runbook says to use merge commits.
- `scripts/visual-qa/tests/check.test.mjs`, on `master`, is written for Node's own test runner, and the unit suite loads it too. There one of its sub-tests prints `not ok` (`The "file" argument must be of type string`) without failing the run.
- The Apple Silicon job of Seedit's test workflow was cancelled by GitHub for lack of a runner in several runs, the one on the current head of 952 included (row S3). Re-run it from the pull request's Checks tab before merging 952.

### Other

- BSIP-13 describes a payout Safe with 6 keys and a threshold of 4. On mainnet the Safe has 5 owners and a threshold of 4 (read on 2026-12-22).
