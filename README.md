<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="public/mintpass-dark.png" />
  <img src="public/mintpass.png" alt="MintPass logo" width="100" />
</picture>

# MintPass

A paid, non-transferable, expiring pass on Ethereum mainnet.

[Website](https://mintpass.org) · [Contract](contracts/MintPass.sol) · [Deploy config](deploy/config.ts)

</div>

Each Bitsocial app deploys its own MintPass: **5chan Pass** for [5chan](https://github.com/bitsocialnet/5chan) and **Seedit Gold** for [Seedit](https://github.com/bitsocialnet/seedit). Holding a valid pass lets its holder vote in directory contests and post without solving a captcha on communities that check it.

- **Priced in USD, paid in ETH.** The price is converted with the Chainlink ETH/USD feed. Nobody has to update prices by hand, and no stablecoin is involved.
- **Anyone can buy for any address.** Call `purchase(to, planId)`. The payer (for example MetaMask) and the holder (for example a 5chan account's built-in address) can differ. Excess ETH is refunded to the payer.
- **One token per address.** Buying again for the same address renews that token; it never mints a second one. A pass can be paid up at most 10 years ahead.
- **Locked forever (ERC-5192).** The token cannot be transferred, approved or burned. There is no admin mint.
- **Direct payouts.** Proceeds go straight to a payout address. Changing the payout address is the only privileged action, and it takes two steps.

## Deployments

| Deployment | Name | Symbol | Address |
| --- | --- | --- | --- |
| `5chan-pass` | 5chan Pass | `5PASS` | [0x4BA3284235410C21cb61132f60d3c1d617355eeF](https://etherscan.io/address/0x4BA3284235410C21cb61132f60d3c1d617355eeF) |
| `seedit-gold` | Seedit Gold | `SGOLD` | [0x87e63A5115cC95c8cd9b94819140c58F5469FF35](https://etherscan.io/address/0x87e63A5115cC95c8cd9b94819140c58F5469FF35) |

Both deployments sell the same plans:

| Plan | Duration | Price |
| --- | --- | --- |
| 0 | 365 days | $30 |
| 1 | 3 × 365 days | $60 |

> [!NOTE]
> MintPass v1 (2025) minted a testnet NFT after SMS phone verification and shipped the `@bitsocial/mintpass-challenge` package. That approach is retired and the package is deprecated; its code remains in this repository's git history. Free posting now uses [`@bitsocial/evm-contract-challenge`](https://github.com/bitsocialnet/evm-contract-challenge) against a MintPass.

## Why `balanceOf` reflects expiry

`balanceOf(owner)` returns **1 while the owner's pass is unexpired and 0 otherwise**. This deliberately departs from ERC-721 (see the NatSpec in `contracts/MintPass.sol`). The token still exists after expiry: `ownerOf` returns the holder, `locked` returns true, and a renewal extends the same token.

This lets both consumers honor expiry with no code changes:

- **Directory voting** (`@bitsocial/pubsub-voting`, gate rule `erc5192-min-balance`) reads `balanceOf(voter) >= min` (default `min` is 1). It also requires `supportsInterface(0xb45a3c0e)` to be true, and otherwise admits nobody. The pass is non-transferable, unburnable and cannot be reissued, so one pass backs exactly one wallet's vote (see "Does one Pass mean one vote?" in that repo's `DESIGN.md`). The rule falls back to the ballot's pinned block when the current head reads 0. A vote cast while the pass was valid therefore stays live until the vote itself expires, even if the pass expires first. New votes need a valid pass.
- **Free posting** (`@bitsocial/evm-contract-challenge`) checks `balanceOf(address) > 0`.

Other consequences to keep in mind:

- `balanceOf(ownerOf(id))` can be 0.
- Balances change with time, with no transaction and no event.
- Indexers that count `Transfer` events will over-count expired passes.

## Interface

| Function | Notes |
| --- | --- |
| `purchase(address to, uint256 planId) payable returns (uint256 tokenId)` | Mints if `to` has no pass (`expiresAt = now + duration`). Otherwise renews: `expiresAt = max(expiresAt, now) + duration`, at most `MAX_PREPAID` (10 × 365 days) past now. Forwards exactly the quote to `payout` and refunds the excess to `msg.sender`. |
| `quote(uint256 planId) view returns (uint256 wei)` | The price in wei, rounded up. The UI should send `quote` plus a small buffer; the excess is refunded. |
| `plans()`, `planCount()` | `Plan { uint64 duration; uint128 priceUsdCents }`. The plan id is the array index. |
| `tokenOf(address)`, `expiresAt(tokenId)`, `isValid(address)` | `tokenOf` returns 0 if the address has no pass. Token ids start at 1. A pass is valid while `block.timestamp < expiresAt`. |
| `sinceOf(address)` | When the address first bought a pass, as a timestamp; 0 if it never did. Renewals and a lapse do not change it. It does not say the pass is valid now: check `balanceOf` for that. |
| `balanceOf`, `ownerOf`, `locked`, `supportsInterface`, `tokenURI` | ERC-721 + ERC-5192. `tokenURI` returns on-chain JSON (a base64 data URI) with `expiresAt` and `since` attributes. |
| `proposePayout(address)`, `acceptPayout()`, `pendingPayout()` | **The only privileged action.** The current payout proposes a new address (emits `PayoutProposed`); nothing changes until that address calls `acceptPayout` (emits `PayoutChanged`). A new proposal replaces a pending one. |

`purchase` and `quote` revert when the feed's:

- answer is `<= 0`;
- `updatedAt` is 0 or in the future;
- answer is older than `maxStaleness`.

### Cancelling a pending payout handover

Pending proposals never expire. Make both calls from the current payout address. If the payout is a Safe, execute them through that Safe.

1. **Replace the nominee.** Call `proposePayout(currentPayout)` with the address returned by `payout()`. The previous nominee can still accept until this call succeeds. After that, only the current payout can accept.
2. **Clear the proposal.** Call `acceptPayout()`. This resets `pendingPayout()` to the zero address and leaves `payout()` unchanged.

## Develop

Use the Node.js version in `.nvmrc` and Corepack-managed Yarn 4 for both the contract and the website.

```sh
yarn install
yarn test          # 91 tests (the fork tests are skipped)
yarn test:fork     # mainnet-fork test against the real feed (FORK_TEST_RPC_URL, default publicnode)
yarn gas           # deterministic gas numbers
yarn test:gas      # hardhat-gas-reporter over the unit tests
yarn coverage      # solidity-coverage
yarn typecheck
yarn test:fuzz     # Foundry fuzz and invariant suite (test/foundry), then a check that the invariant runs did real work
yarn test:fuzz:ci  # the same with fewer runs
yarn check:bytecode  # Foundry and Hardhat build the same MintPass bytecode
```

The toolchain is Hardhat 2.29.1, solc 0.8.30 (optimizer 200 runs, `evmVersion` prague) and OpenZeppelin Contracts 5.6.1. Every dependency version is pinned exactly.

`yarn test:fuzz` needs [Foundry](https://getfoundry.sh)'s `forge` on your `PATH`; Yarn does not install it. The suite was written against forge 1.10.1. `foundry.toml` repeats the compiler settings above so that Foundry tests the bytecode Hardhat deploys. If the invariant campaign fails with `failed to set up invariant testing environment: call reverted` on `invariant_01` and zero runs, a check inside the handler failed: that is a finding about the contract, not a broken setup. The reason is in the output line that contains `"failure_type":"handler_assertion"`.

On every compile, solc prints one warning about transient storage. It comes from OpenZeppelin's `ReentrancyGuardTransient`, which is the documented safe use (OpenZeppelin deprecated the storage-based guard in 5.6).

## Deploy

Parameters live in `deploy/config.ts`: names, symbols, plans, feed addresses and staleness bounds. The deploy script reads the deployer key only from `DEPLOYER_PRIVATE_KEY`.

> [!IMPORTANT]
> The deploy script is a dry run unless you set `DRY_RUN=0`. It also loads `.env`, so write `DRY_RUN=1` in every dry run: a `DRY_RUN=0` left there by a rehearsal would make it a real deployment.

```sh
# Dry run. Reads the live feed, simulates the constructor, estimates gas and cost, sends nothing.
DEPLOYMENT=5chan-pass PAYOUT_ADDRESS=0x... DRY_RUN=1 yarn deploy --network mainnet

# Full rehearsal on a local mainnet fork: deploy, post-deploy checks and a smoke purchase.
DEPLOYMENT=seedit-gold PAYOUT_ADDRESS=0x... DRY_RUN=0 yarn deploy:fork

# Real deployment: follow the launch runbook linked in docs/OPERATIONS.md. The key is read from DEPLOYER_PRIVATE_KEY in the environment; do not type it into a command.
DEPLOYMENT=5chan-pass PAYOUT_ADDRESS=0x... DRY_RUN=0 yarn deploy --network mainnet
yarn hardhat verify --network mainnet --constructor-args deployments/5chan-pass-mainnet.args.js <address>
```

| Network | Feed (ETH/USD proxy) | `maxStaleness` |
| --- | --- | --- |
| mainnet | `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419` | 7200 s (two 1 h heartbeats) |
| sepolia | `0x694AA1769357215DE4FAC081bf1f309aDC325306` | 86400 s (testnet feeds are less reliable) |

### Deployment records

A real deploy writes `deployments/<deployment>-<network>.json` and an `.args.js` file for verification, both before it sends the transaction. The record starts with status `broadcasting`, the deployer nonce and the address the contract will get, and becomes `deployed` after two confirmations. On mainnet and sepolia the script refuses to deploy a pass that already has a record.

### Recovering an interrupted deploy

If a run stops while the record is still `broadcasting`, only the deployer's transaction with the recorded nonce can put a contract at the recorded address. Another pass deployed from the same key takes that nonce too, as does this pass sent with other values. So neither code at the address nor a matching name is enough; the script's refusal message spells out the cases:

- The nonce is used and the address holds this pass deployed with every recorded value: `name()`, `symbol()`, `priceFeed()`, `maxStaleness()` and `plans()` match the record's `constructorArgs`, and so does the initial payout. The payout can be rotated after deploying, so the initial payout is the `previousPayout` of the contract's first `PayoutChanged` event, or `payout()` if there is none. That is the deployment. Keep the record. Matching values do not show which build was deployed, so before you use the address, check that its transaction carried the reviewed bytes ([launch runbook](https://github.com/bitsocialnet/mintpass/blob/20cf7a199c0eda6e7e33f0d4ee18a8571d25a936/docs/DEPLOY-RUNBOOK.md), step 6.1).
- The nonce is used and the address has no code, holds another contract, or holds this pass deployed with any other value, such as another initial payout: this deploy can never land. Delete the record and deploy again.
- The nonce is not used yet: the deploy can still land. Wait for it, or use up the nonce with a 0 ETH transfer from the deployer to itself at that nonce, and delete the record once that transfer is mined. Deploying the other pass from the same key also uses that nonce.

## Gas

These numbers come from `yarn gas`, which runs on the in-process network with a mock feed. The payout is an existing account.

| Operation | Gas |
| --- | --- |
| Deploy (2 plans) | 2,342,178 |
| First mint, exact payment | 132,597 |
| First mint (gift), with refund | 139,512 |
| Renewal, exact payment | 63,896 |
| Renewal, with refund | 70,823 |
| `proposePayout` | 47,742 |
| `acceptPayout` | 28,291 |

The real Chainlink proxy adds about 5.5k gas per purchase. The fork test measured 145,025 for a first mint and 76,348 for a renewal, both with refund. Runtime bytecode is 9,787 bytes, under the 24,576-byte limit.

## Risks

- **Chainlink dependency.**
  - If the feed is stale (older than `maxStaleness`), returns a non-positive answer, or reverts, `quote` and `purchase` revert until the feed updates. Existing passes keep working.
  - There is no admin to switch feeds. If Chainlink ever deprecates this proxy, the contract can no longer sell passes. The fix is a new deployment, and consumers (voting criteria, challenge config) would have to point at it.
- **Payout key loss.**
  - Only the payout can propose a new payout. If its key is lost, all future proceeds go to the lost address, and no one can redirect them.
  - Anyone who controls a mistyped address can accept the handover. [Cancel the proposal](#cancelling-a-pending-payout-handover) before they accept.
  - A payout that rejects ETH blocks every purchase until it hands the role over.
- **Price feed malfunction.** A wildly wrong feed answer could make passes nearly free until Chainlink corrects it. Passes cannot be revoked, so `MAX_PREPAID` caps how far ahead any pass can be paid (10 years).
- **No refunds.** Time is prepaid and cannot be cancelled. Renewals stack.
- **Unsolicited gifts.** Anyone can mint a pass to any address or extend one. The recipient cannot refuse it or burn it.
- **Contract payers must accept ETH refunds.** Otherwise they must send the exact quote, or the purchase reverts.

## Website

`web/` is the React + Vite + strict TypeScript source for [mintpass.org](https://mintpass.org). It is an independent Yarn 4 project with its own lockfile.

```sh
cd web
corepack yarn install --immutable
yarn start
```

`yarn start` opens `https://mintpass.localhost` through Portless. Linked worktrees get a branch-prefixed URL. `BROWSER=none yarn start` skips browser opening; `PORTLESS=0 yarn start` runs Vite directly. From the repository root, first install the website dependencies with `corepack yarn --cwd web install --immutable`; then `yarn start` delegates to the website.

Installing Portless leaves an existing proxy running with its old network settings. Once the shared proxy is idle, run `yarn portless proxy stop` from `web/`, then `yarn start`. The updated proxy listens on loopback by default.

Agentation and element-source run only in development. Agentation provides visual annotations, while `window.__ELEMENT_SOURCE__.resolveElementInfo(element)` maps DOM elements back to React source. `yarn agent:verify` runs lint, formatting, strict type checking, the production build, and React Doctor. Shared agent skills are in `.agents/skills/`, with website guidance in `web/AGENTS.md`.

`yarn build` produces `web/dist/` with pre-rendered home and 404 pages and hydrates them in the browser. `yarn preview` serves that build locally. Vercel's `mintpass-org` project uses Root Directory `web`, the pinned Yarn install/build commands in `web/vercel.json`, and output directory `dist`. Existing retired-route redirects and security headers are preserved. Pushes to `master` deploy it. The root `.vercelignore` uploads only `web/` and excludes environment files.

To deploy by hand from a checkout of `master`:

```sh
vercel link --yes --project mintpass-org --scope toms-projects-2188af94
vercel deploy --prod
```

## Security notes

- **Reentrancy.** `purchase` is `nonReentrant` and follows checks-effects-interactions: all state and events come before the two ETH transfers. Tests cover payers and payouts that re-enter.
- **Rounding.** The price uses `Math.mulDiv` rounded up, so it never undercharges and never quotes 0. It is checked against a reference formula across 0, 6, 8 and 18 feed decimals.
- **Overflow.** Expiry is `SafeCast.toUint64` and reverts instead of wrapping. The token counter uses checked arithmetic. Feed decimals are capped at 18.
- **Stale and invalid oracle data.** Covered by the revert conditions above.
- **Transfer, approve and burn paths.** None exist: `_update` only allows mints, and `approve` and `setApprovalForAll` revert.
- **Griefing via `to`.** Minting uses `_mint`, not `_safeMint`, so it never calls into `to`. Gifts and renewals by third parties only add time, up to `MAX_PREPAID`.
- **Deploy safety.** `test/config.test.ts` pins the deploy parameters; the deploy script saves its record, with the contract's address, before it sends the deploy transaction, refuses a second live deployment of the same pass, and checks every plan on-chain afterwards.

> [!CAUTION]
> The contract has not had an external audit. [docs/DEPLOYER-REVIEW.md](docs/DEPLOYER-REVIEW.md) is the deployer's own review, with its recommendation on a paid one.

## License

MIT
