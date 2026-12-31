# Static analysis: Slither and Aderyn on the deploy build

Run on 2026-12-24, after the decisions of the [launch runbook](https://github.com/bitsocialnet/mintpass/blob/20cf7a199c0eda6e7e33f0d4ee18a8571d25a936/docs/DEPLOY-RUNBOOK.md), step 0. This is the second condition of section 6 of [DEPLOYER-REVIEW.md](DEPLOYER-REVIEW.md): run both analysers on what is deployed and read every result.

## Result

**Nothing either tool reported should stop or delay the deploy.** No result was judged a defect of `contracts/MintPass.sol`, so no test was added and the contract is unchanged.

| Tool | Reported | real | false positive | informational |
| --- | --- | --- | --- | --- |
| Slither 0.11.6, 102 detectors | 75 results | 0 | 16 | 59 |
| Aderyn 0.6.8, 88 detectors | 24 instances of 9 issues | 0 | 4 | 20 |

- `real`: a defect or a risk in what gets deployed.
- `false positive`: what the tool says is not true of this code.
- `informational`: what the tool says is true, and it is by design, a style note, or in code that is never deployed.

Where the results are: Slither has 8 in `contracts/MintPass.sol`, 60 in OpenZeppelin Contracts 5.6.1, 6 in the test doubles under `contracts/test/`, and one about version pragmas across all files. Aderyn has 5 instances in `contracts/MintPass.sol`, 4 in the two interface files and 15 in the test doubles.

## How the verdicts were reached

All of this was done by AI agents, as the review was. Every result was triaged twice: once by the agent that ran the tools, and once by a separate reviewer that was given the raw output and the clone and none of the first verdicts. Both found nothing real. They gave the same verdict to all 75 Slither results and to 23 of the 24 Aderyn instances. They differed on H-2.2, which is in a test double: the reviewer's verdict, false positive, is the one recorded, because the two calls it concerns are view calls.

The column "In deployed code" says whether the compiler emitted any instruction of the reported function into `MintPass`, read from the source maps of the Hardhat build. The two triages computed it separately and agree: of the 55 results about OpenZeppelin functions, 23 are in `MintPass`'s code and 32 are not.

This is not the short independent review of the fifth condition of the review. That condition stays open.

## Properties the results point at

None is a defect, and none is new: each is in [DEPLOYER-REVIEW.md](DEPLOYER-REVIEW.md), and the maintainer accepted the permanent properties on 2026-12-24 (runbook step 0, decision 4).

- **The payout must accept ETH** (S1, S68). A payout that reverts stops every sale until it hands the role on (money-1). Runbook steps 2 and 3 check the Safe before the deploy.
- **Only the feed's answer and its age are checked** (S16, S24). The answer has to be positive and at most 7,200 s old; nothing bounds it from above (oracle-3), and a feed that stops answering ends sales (oracle-1).
- **A pass is minted without asking the receiver** (L-6.1). Anyone can buy a pass for any address, contracts included, and it can never be moved or removed.
- **The compiler and library versions are fixed for good** (S62 to S67, L-1, L-7): solc 0.8.30 and OpenZeppelin Contracts 5.6.1.

## What was analysed

The contract as it will be deployed: `master` (`eb54741`) with pull requests 45 (`38181a4`), 46 (`67f75b2`) and 48 (`89b01bc`) merged in that order, in a fresh clone, never pushed. The merged tree is the tree of pull request 48 at `89b01bc` (`git rev-parse '89b01bc^{tree}'` prints `25ea872793b13a2e01e8024ce1654bdf0c7fdd80`). The commits on that pull request after `89b01bc` change only files in `docs/`: `git diff --stat 89b01bc HEAD -- . ':!docs'` prints nothing.

The commit that will be deployed does not exist yet, because the three pull requests are not merged. The condition is met for this source and these compiler settings. It holds for the deploy commit only if the deploy clone prints the bytecode line and the checksums below in runbook step 2. If it does not, both tools have to be run again.

Before the analysers ran, that clone printed the values the runbook expects:

- creation bytecode: `9787 11618 0x1b7253d8fca67ea602291d74464959b477bf41ab015756da763bf68ae29a1ee7` (runbook step 2);
- the three checksums of runbook step 2 for `contracts/MintPass.sol`, `hardhat.config.ts` and `deploy/config.ts`;
- init code hashes `0xe2d916b857c1930b4625d5ea82b6a6b002c210f8de3aa0e8b9c7c0c1ce09e844` (5chan Pass) and `0x7e00f57054d504456cb41938fd2fe5380811104400b4634d48092eda4429c9ab` (Seedit Gold), for the payout Safe `0x442A54b2AFEe1db441Df5aA825059d663c96AA6E` and 7,200 s, from the command of row M17 in [launch-status.md](launch-status.md) and again from the two mainnet dry runs of the deploy script.

A deploy clone that prints the same bytecode line and checksums in runbook step 2 holds the same `MintPass.sol`, the same imported sources and the same compiler settings that were analysed here. The hash does not cover the four test doubles, which both tools also read; they are never deployed.

Scope of each run:

- Slither compiled through Foundry (`forge build`, its default when a project has both Foundry and Hardhat settings) and analysed 27 contracts: everything under `contracts/`, test doubles and interfaces included, and the OpenZeppelin files they import. It skips `test/foundry/` by default. `yarn check:bytecode` (row M5) shows that Foundry and Hardhat produce the same bytecode.
- Aderyn analysed the 7 Solidity files under `contracts/`.

## Tools

| Tool | Version | Publisher and source | Installed as |
| --- | --- | --- | --- |
| Slither | 0.11.6 (2026-07-28), with crytic-compile 0.4.2 | Trail of Bits; `slither-analyzer==0.11.6` from PyPI, wheel sha256 `01f809198d3f171e2d768569c0054c96af5736614e183c64f42c9b51636c33c1` | `pip install` into a Python 3.12 virtual environment. The 47 installed packages are in [static-analysis/slither-pip-freeze.txt](static-analysis/slither-pip-freeze.txt) |
| Aderyn | 0.6.8 (2026-01-22) | Cyfrin; `source.tar.gz` of release `aderyn-v0.6.8` at github.com/Cyfrin/aderyn, sha256 `2d4afdb52bae30f8488e5d9470a281d284c0b286455b61b474e6c2e7dafe343a`, equal to the release's `sha256.sum` | `cargo build --release --locked -p aderyn` with the toolchain its `rust-toolchain.toml` pins, `nightly-2025-09-20` |

**Aderyn is retired.** Its publisher stopped maintaining it and withdrew the binaries, the npm package and the installers on 2026-11-13; the release keeps the source archive and the checksums. 0.6.8 is the last version, so its detectors are those of January 2026. It was built from the publisher's own source archive, with the dependency versions its `Cargo.lock` pins. It still counts as evidence from a second tool, which is what the review asked for, but nobody will update it.

Each tool ran once, from the root of the clone, with its default detectors and no exclusions:

```sh
slither . --json <out>/slither.json > <out>/slither-0.11.6.txt 2>&1
aderyn . -o <out>/aderyn-report.md
```

`<out>` is a folder beside the clone, so the reports were written outside it.

Raw output: [static-analysis/slither-0.11.6.txt](static-analysis/slither-0.11.6.txt) and [static-analysis/aderyn-0.6.8-report.md](static-analysis/aderyn-0.6.8-report.md). They are unchanged, except that the path of the clone in two lines of Slither's output is shortened to `<clone>`. The links in Aderyn's report point into the clone and do not work here; use the locations in the table below. Slither exits with status 255 whenever it reports anything. Its JSON output (2.4 MB, the same 75 results) is not in the repository.

To repeat the runs, check out pull request 48 at `89b01bc`, which has the tree that was analysed, and run `yarn install --immutable`.

- Slither: `python3.12 -m venv <venv>`, then `<venv>/bin/pip install slither-analyzer==0.11.6`. It needs Foundry on the `PATH`, runs `forge clean` and a forced `forge build` first, and refuses to overwrite an existing JSON file.
- Aderyn: download `source.tar.gz` from the release, compare its sha256 with the value above, unpack it, and run the `cargo build` line in the unpacked folder. `rustup` fetches the pinned toolchain. The binary is `target/release/aderyn`.

## Slither: every result

S1 to S75 number the results in the order of Slither's JSON output. The raw text holds the same 75 results under the same detector headings, in another order within a heading, so find a result there by its detector and location. Impact is Slither's own rating. "In deployed code" is `yes` for `MintPass.sol`, `no` for a test double, and for a library function says whether `MintPass` contains any of it; `-` marks results about version pragmas.

| # | Detector | Impact | Location | In deployed code | Verdict | Reason |
| --- | --- | --- | --- | --- | --- | --- |
| S1 | `arbitrary-send-eth` | High | `contracts/MintPass.sol`:170-205 (line 198) | yes | false positive | The destination is `payout`, not an address the caller chooses: it is validated at construction and changes only when the current payout calls `proposePayout` and the nominee calls `acceptPayout`. The value sent is the quote, out of the buyer's own `msg.value`. |
| S2 | `incorrect-exp` | High | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, line 259 | yes | false positive | The `^` in `(3 * denominator) ^ 2` is the XOR that seeds a Newton iteration, not a mistyped power. The line is on the 512-bit path, which `MintPass` never takes: `_weiFor` passes a price below 2^128 and a factor of at most 10^36, so the product fits in 256 bits and `mulDiv` returns on line 215. |
| S3 | `incorrect-exp` | High | OpenZeppelin `utils/Base64.sol`, `Base64._encode(bytes,bool)`, line 83 | yes | false positive | The `xor` switches the table to the URL-safe alphabet on purpose. `tokenURI` uses `Base64.encode`, which passes `false`, so nothing is switched. |
| S4 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 247, 274 | yes | false positive | No precision is lost: the division by `twos` is exact, and the multiplications are Newton steps of a modular inverse. All of it is on the 512-bit path that `MintPass` never takes (see S2). |
| S5 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.invMod(uint256,uint256)`, lines 339, 341-348 | no | false positive | Euclid's algorithm: the truncated quotient is the point. Not in `MintPass`'s code. |
| S6 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 244, 268 | yes | false positive | No precision is lost: the division by `twos` is exact, and the multiplications are Newton steps of a modular inverse. All of it is on the 512-bit path that `MintPass` never takes (see S2). |
| S7 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 244, 259 | yes | false positive | No precision is lost: the division by `twos` is exact, and the multiplications are Newton steps of a modular inverse. All of it is on the 512-bit path that `MintPass` never takes (see S2). |
| S8 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 244, 266 | yes | false positive | No precision is lost: the division by `twos` is exact, and the multiplications are Newton steps of a modular inverse. All of it is on the 512-bit path that `MintPass` never takes (see S2). |
| S9 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 244, 267 | yes | false positive | No precision is lost: the division by `twos` is exact, and the multiplications are Newton steps of a modular inverse. All of it is on the 512-bit path that `MintPass` never takes (see S2). |
| S10 | `divide-before-multiply` | Medium | OpenZeppelin `utils/Base64.sol`, `Base64._encode(bytes,bool)`, line 70 | yes | false positive | `4 * ((len + 2) / 3)` is the padded Base64 length. Rounding up to whole groups of three bytes is the point. |
| S11 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 244, 264 | yes | false positive | No precision is lost: the division by `twos` is exact, and the multiplications are Newton steps of a modular inverse. All of it is on the 512-bit path that `MintPass` never takes (see S2). |
| S12 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 244, 263 | yes | false positive | No precision is lost: the division by `twos` is exact, and the multiplications are Newton steps of a modular inverse. All of it is on the 512-bit path that `MintPass` never takes (see S2). |
| S13 | `divide-before-multiply` | Medium | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 244, 265 | yes | false positive | No precision is lost: the division by `twos` is exact, and the multiplications are Newton steps of a modular inverse. All of it is on the 512-bit path that `MintPass` never takes (see S2). |
| S14 | `divide-before-multiply` | Medium | OpenZeppelin `utils/Base64.sol`, `Base64._decode(bytes)`, line 150 | no | false positive | Three bytes for every four characters; the floor is intended. Not in `MintPass`'s code. |
| S15 | `unused-return` | Medium | `contracts/test/ReentrantReceiver.sol`:29-42 | no | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| S16 | `unused-return` | Medium | `contracts/MintPass.sol`:362-378 (line 363) | yes | informational | By design: of `latestRoundData` only `answer` and `updatedAt` are used, and both are checked. `roundId`, `startedAt` and `answeredInRound` are ignored on purpose; `test/foundry/MintPass.feedFields.t.sol` pins that. |
| S17 | `unused-return` | Medium | `contracts/test/ReentrantReceiver.sol`:29-42 | no | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| S18 | `missing-zero-check` | Low | `contracts/test/ReentrantReceiver.sol`:18 | no | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| S19 | `missing-zero-check` | Low | `contracts/MintPass.sol`:234 (line 237) | yes | false positive | `_requireValidPayout(newPayout)` on line 236 reverts for the zero address before the assignment on line 237. Slither does not follow the private function. |
| S20 | `missing-zero-check` | Low | `contracts/MintPass.sol`:132 (line 152) | yes | false positive | `_requireValidPayout(payout_)` on line 137 reverts for the zero address before the assignment on line 152. |
| S21 | `reentrancy-benign` | Low | `contracts/test/ReentrantReceiver.sol`:29-42 | no | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| S22 | `reentrancy-benign` | Low | `contracts/test/ReentrantReceiver.sol`:29-42 | no | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| S23 | `timestamp` | Low | `contracts/MintPass.sol`:278-280 (line 279) | yes | informational | By design: a pass ends at a timestamp. On mainnet the slot sets the block time, so a proposer cannot choose it; a transaction can only land in a later block. |
| S24 | `timestamp` | Low | `contracts/MintPass.sol`:362-378 (line 365) | yes | informational | By design: the staleness check has to compare with the block time, which on mainnet the slot sets. |
| S25 | `timestamp` | Low | `contracts/MintPass.sol`:170-205 (line 186) | yes | informational | By design: the ten-year prepaid limit is measured from the block time. |
| S26 | `assembly` | Informational | OpenZeppelin `utils/math/SafeCast.sol`, `SafeCast.toUint(bool)`, lines 1158-1160 | yes | informational | `iszero(iszero(b))` on a stack value, used for the rounding of every quote. |
| S27 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tstore(TransientSlot.Uint256Slot,uint256)`, lines 161-163 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S28 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.tryModExp(bytes,bytes,bytes)`, lines 463-472 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S29 | `assembly` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes._unsafeReadBytesOffset(bytes,uint256)`, lines 328-330 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S30 | `assembly` | Informational | OpenZeppelin `token/ERC721/utils/ERC721Utils.sol`, `ERC721Utils.checkOnERC721Received(address,address,address,uint256,bytes)`, lines 43-45 | yes | informational | Compiled in through the inherited `safeTransferFrom`. That calls `transferFrom` first, which reverts for every pass (`Soulbound`), so this block, which only passes on a receiver's revert data, never runs for a pass. |
| S31 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.log2(uint256)`, lines 655-657 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S32 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tload(TransientSlot.Int256Slot)`, lines 170-172 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S33 | `assembly` | Informational | OpenZeppelin `utils/Strings.sol`, `Strings.toChecksumHexString(address)`, lines 113-115 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S34 | `assembly` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.replace(bytes,uint256,bytes,uint256,uint256)`, lines 167-169 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S35 | `assembly` | Informational | OpenZeppelin `utils/Panic.sol`, `Panic.panic(uint256)`, lines 51-55 | yes | informational | Called only from the 512-bit path of `mulDiv` (see S2). |
| S36 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tstore(TransientSlot.Bytes32Slot,bytes32)`, lines 143-145 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S37 | `assembly` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.splice(bytes,uint256,uint256)`, lines 123-126 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S38 | `assembly` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.toNibbles(bytes)`, lines 211-244 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S39 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tload(TransientSlot.Bytes32Slot)`, lines 134-136 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S40 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tload(TransientSlot.BooleanSlot)`, lines 116-118 | yes | informational | The reentrancy guard of `purchase` (`ReentrancyGuardTransient`) reads one transient storage slot. Needs EIP-1153, which mainnet has. |
| S41 | `assembly` | Informational | OpenZeppelin `utils/Strings.sol`, `Strings._unsafeWriteBytesOffset(bytes,uint256,bytes1)`, lines 528-530 | yes | informational | Part of `escapeJSON` (see S43). |
| S42 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tstore(TransientSlot.AddressSlot,address)`, lines 107-109 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S43 | `assembly` | Informational | OpenZeppelin `utils/Strings.sol`, `Strings.escapeJSON(string)`, lines 468-470, 499-502 | yes | informational | `tokenURI` escapes the pass name with it. The name is fixed at deployment (`5chan Pass`, `Seedit Gold`) and holds nothing to escape. The library marks the block memory-safe; that was not audited here. |
| S44 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.mulDiv(uint256,uint256,uint256)`, lines 229-236, 242-251 | yes | informational | Both assembly blocks are on the 512-bit path that `MintPass` never takes (see S2). |
| S45 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.mul512(uint256,uint256)`, lines 41-45 | yes | informational | `mul` and `mulmod` on stack values, in every quote. |
| S46 | `assembly` | Informational | OpenZeppelin `utils/Strings.sol`, `Strings.toString(uint256)`, lines 47-49, 52-54 | yes | informational | `tokenURI` uses it for the token id and the two timestamps. |
| S47 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tload(TransientSlot.Uint256Slot)`, lines 152-154 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S48 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tload(TransientSlot.AddressSlot)`, lines 98-100 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S49 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tstore(TransientSlot.Int256Slot,int256)`, lines 179-181 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S50 | `assembly` | Informational | OpenZeppelin `utils/Strings.sol`, `Strings._unsafeReadBytesOffset(bytes,uint256)`, lines 515-517 | yes | informational | Part of `escapeJSON` (see S43). |
| S51 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.tryMul(uint256,uint256)`, lines 76-80 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S52 | `assembly` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.slice(bytes,uint256,uint256)`, lines 93-95 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S53 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.tryMod(uint256,uint256)`, lines 105-108 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S54 | `assembly` | Informational | OpenZeppelin `utils/Base64.sol`, `Base64._encode(bytes,bool)`, lines 72-138 | yes | informational | `tokenURI` uses it. `testFuzz_tokenURI_reportsExpiryAndSince` decodes its output. |
| S55 | `assembly` | Informational | OpenZeppelin `utils/Base64.sol`, `Base64._decode(bytes)`, lines 157-232 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S56 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.tryDiv(uint256,uint256)`, lines 92-95 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S57 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math._zeroBytes(bytes)`, lines 482-484 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S58 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.tryModExp(uint256,uint256,uint256)`, lines 413-434 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S59 | `assembly` | Informational | OpenZeppelin `utils/TransientSlot.sol`, `TransientSlot.tstore(TransientSlot.BooleanSlot,bool)`, lines 125-127 | yes | informational | The reentrancy guard of `purchase` (`ReentrancyGuardTransient`) writes one transient storage slot. Needs EIP-1153, which mainnet has. |
| S60 | `assembly` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.concat(bytes[])`, lines 194-196 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S61 | `assembly` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.add512(uint256,uint256)`, lines 26-29 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S62 | `pragma` | Informational | `contracts/MintPass.sol`:2 and 24 other files | - | informational | `MintPass.sol` pins 0.8.30; the interfaces and OpenZeppelin use ranges. One compiler, 0.8.30, builds all of them. |
| S63 | `solc-version` | Informational | OpenZeppelin `token/ERC721/utils/ERC721Utils.sol`:4 and 7 other files | - | informational | The file's version range admits compilers with known bugs; this build compiles every file with solc 0.8.30. Slither's own list of compiler bugs does not reach 0.8.30: the 13 bugs Solidity lists for it are checked one by one in section 1 of the review. |
| S64 | `solc-version` | Informational | OpenZeppelin `token/ERC721/IERC721Receiver.sol`:4 | - | informational | The file's version range admits compilers with known bugs; this build compiles every file with solc 0.8.30. Slither's own list of compiler bugs does not reach 0.8.30: the 13 bugs Solidity lists for it are checked one by one in section 1 of the review. |
| S65 | `solc-version` | Informational | OpenZeppelin `interfaces/draft-IERC6093.sol`:4 | - | informational | The file's version range admits compilers with known bugs; this build compiles every file with solc 0.8.30. Slither's own list of compiler bugs does not reach 0.8.30: the 13 bugs Solidity lists for it are checked one by one in section 1 of the review. |
| S66 | `solc-version` | Informational | OpenZeppelin `token/ERC721/IERC721.sol`:4 and `token/ERC721/extensions/IERC721Metadata.sol`:4 | - | informational | The file's version range admits compilers with known bugs; this build compiles every file with solc 0.8.30. Slither's own list of compiler bugs does not reach 0.8.30: the 13 bugs Solidity lists for it are checked one by one in section 1 of the review. |
| S67 | `solc-version` | Informational | OpenZeppelin `utils/introspection/IERC165.sol`:4 | - | informational | The file's version range admits compilers with known bugs; this build compiles every file with solc 0.8.30. Slither's own list of compiler bugs does not reach 0.8.30: the 13 bugs Solidity lists for it are checked one by one in section 1 of the review. |
| S68 | `low-level-calls` | Informational | `contracts/MintPass.sol`:170-205 (lines 198, 202) | yes | informational | Deliberate: `call` lets a Safe receive the payment and lets a buyer that is a contract receive the excess, which the 2,300 gas of `transfer` may not allow. Both results are checked, every state change comes first, and `purchase` is `nonReentrant`. |
| S69 | `too-many-digits` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.toNibbles(bytes)`, lines 226-229 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S70 | `too-many-digits` | Informational | OpenZeppelin `utils/math/Math.sol`, `Math.log2(uint256)`, line 656 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S71 | `too-many-digits` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.reverseBytes32(bytes32)`, lines 265-267 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S72 | `too-many-digits` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.toNibbles(bytes)`, lines 222-225 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S73 | `too-many-digits` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.reverseBytes16(bytes16)`, lines 282-284 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S74 | `too-many-digits` | Informational | OpenZeppelin `utils/Bytes.sol`, `Bytes.reverseBytes32(bytes32)`, lines 268-270 | no | informational | The compiler emits no instruction of this function into `MintPass`. A style note about the library. |
| S75 | `constable-states` | Optimization | `contracts/test/MockAggregator.sol`:9 | no | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |

## Aderyn: every instance

The id is Aderyn's issue number and the instance's position under it in the report.

| # | Issue | Location | Verdict | Reason |
| --- | --- | --- | --- | --- |
| H-1.1 | Contract locks Ether without a withdraw function | `contracts/test/ReentrantReceiver.sol`:9 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| H-1.2 | Contract locks Ether without a withdraw function | `contracts/test/RejectingReceiver.sol`:7 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| H-2.1 | Reentrancy: State change after external call | `contracts/MintPass.sol`:139 | false positive | The call is `decimals()` on the price feed inside the constructor. It is a view call, so the compiler emits `STATICCALL` and the callee cannot change state, and the contract has no code at its address yet, so there is nothing to re-enter. |
| H-2.2 | Reentrancy: State change after external call | `contracts/test/BalanceProbe.sol`:15 | false positive | The calls are to the view functions `balanceOf` and `isValid`, so the compiler emits `STATICCALL` and the callee cannot write state or re-enter with effect. Also a test double that is never deployed. |
| H-2.3 | Reentrancy: State change after external call | `contracts/test/ReentrantReceiver.sol`:39 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-1.1 | PUSH0 Opcode | `contracts/interfaces/AggregatorV3Interface.sol`:2 | informational | Only matters on chains without `PUSH0`. Both deployments are on Ethereum mainnet, and the build targets `prague`. |
| L-1.2 | PUSH0 Opcode | `contracts/interfaces/IERC5192.sol`:2 | informational | As L-1.1. |
| L-2.1 | State Change Without Event | `contracts/test/BalanceProbe.sol`:13 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-2.2 | State Change Without Event | `contracts/test/MockAggregator.sol`:23 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-2.3 | State Change Without Event | `contracts/test/MockAggregator.sol`:27 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-2.4 | State Change Without Event | `contracts/test/MockAggregator.sol`:33 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-2.5 | State Change Without Event | `contracts/test/MockAggregator.sol`:37 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-2.6 | State Change Without Event | `contracts/test/ReentrantReceiver.sol`:18 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-2.7 | State Change Without Event | `contracts/test/ReentrantReceiver.sol`:29 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-2.8 | State Change Without Event | `contracts/test/RejectingReceiver.sol`:10 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-3.1 | Address State Variable Set Without Checks | `contracts/MintPass.sol`:152 | false positive | `_requireValidPayout(payout_)` on line 137 has already reverted for the zero address. |
| L-3.2 | Address State Variable Set Without Checks | `contracts/MintPass.sol`:237 | false positive | `_requireValidPayout(newPayout)` on line 236 has already reverted for the zero address. |
| L-3.3 | Address State Variable Set Without Checks | `contracts/test/ReentrantReceiver.sol`:19 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-3.4 | Address State Variable Set Without Checks | `contracts/test/ReentrantReceiver.sol`:21 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-4.1 | State Variable Could Be Constant | `contracts/test/MockAggregator.sol`:9 | informational | Test double under `contracts/test/`. The deploy script deploys only `MintPass`, so this code is never on chain. |
| L-5.1 | Unchecked Return | `contracts/MintPass.sol`:300 | informational | By design: `locked()` calls `_requireOwned(tokenId)` only for its revert on a token that was never minted. The owner it returns is not needed. |
| L-6.1 | Unsafe `ERC721::_mint()` | `contracts/MintPass.sol`:192 | informational | By design: `_safeMint` would call back into the holder in the middle of a purchase. A pass cannot be transferred, so a contract that holds one has nothing to forward; whoever buys for a contract address chooses that. |
| L-7.1 | Unspecific Solidity Pragma | `contracts/interfaces/AggregatorV3Interface.sol`:2 | informational | The two interface files use `^0.8.24`. `MintPass.sol` pins 0.8.30, and Hardhat and Foundry are both set to that compiler. |
| L-7.2 | Unspecific Solidity Pragma | `contracts/interfaces/IERC5192.sol`:2 | informational | As L-7.1. |

## What this does not cover

- Both tools match patterns in the source. They do not check that the contract does what it is meant to do; the test suites and the review do that.
- Neither tool analysed the deploy script, the configuration values or the bytecode on chain. Runbook steps 2, 4 and 6 check those.
- The results in OpenZeppelin Contracts 5.6.1 were read for whether the pattern is deliberate and whether `MintPass` reaches the code. The library itself was not audited here.
