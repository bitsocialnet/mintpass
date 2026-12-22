import { expect } from "chai";
import { spawnSync } from "child_process";
import * as fs from "fs";
import * as os from "os";
import * as path from "path";
import { ethers, network } from "hardhat";
import type { FunctionFragment } from "ethers";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { NETWORKS } from "../deploy/config";
import { deployAndRecord, refuseExistingRecord } from "../scripts/deploy-record";

// One test per finding of the pre-deployment review, named after the finding's id. These are characterisation
// tests: each passes because it pins what the contract, or the deploy tooling, does today. The comment on each
// says what deploying it as it is accepts. If a finding about the tooling gets fixed, its test has to change
// with it. The findings that need only the contract's behaviour are in test/foundry/Findings.t.sol, those that
// need the real Chainlink proxy in test/fork.mainnet.test.ts.
describe("review findings", function () {
  const ROOT = path.join(__dirname, "..");
  let dir: string;

  beforeEach(function () {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), "mintpass-findings-"));
  });

  afterEach(function () {
    fs.rmSync(dir, { recursive: true, force: true });
  });

  describe("metadata and ABI", function () {
    async function fixture() {
      const [, payout, alice, bob, carol] = await ethers.getSigners();
      const feed = await ethers.deployContract("MockAggregator", [8, 2500n * 10n ** 8n]);
      const pass = await ethers.deployContract("MintPass", [
        "5chan Pass",
        "5PASS",
        payout.address,
        feed.target,
        7200,
        [{ duration: 365 * 86400, priceUsdCents: 3000 }],
      ]);
      const buy = async (to: string) =>
        (await (await pass.connect(bob).purchase(to, 0, { value: await pass.quote(0) })).wait())!;
      // The untyped ABI: asking the generated types for a function that does not exist is a compile error.
      const abi = new ethers.Interface(pass.interface.fragments);
      return { payout, alice, bob, carol, pass, buy, abi };
    }

    // Accepts: no pass will ever show artwork, and there is no collection-level metadata. How wallets and
    // explorers draw a token without an image is not tested here.
    it("token-2: tokenURI has no image, there is no contractURI, and neither can be added", async function () {
      const { alice, pass, buy, abi } = await loadFixture(fixture);
      await buy(alice.address);
      const uri = await pass.tokenURI(1);
      const meta = JSON.parse(Buffer.from(uri.slice(uri.indexOf(",") + 1), "base64").toString("utf8"));
      expect(Object.keys(meta)).to.deep.equal(["name", "description", "attributes"]);
      expect(abi.getFunction("contractURI")).to.equal(null);
      // Everything that can write state: nothing here sets metadata.
      const writes = abi.fragments
        .filter((f): f is FunctionFragment => ethers.FunctionFragment.isFragment(f) && !f.constant)
        .map((f) => f.name);
      expect([...new Set(writes)].sort()).to.deep.equal(["acceptPayout", "proposePayout", "purchase", "safeTransferFrom", "transferFrom"]);
    });

    // Accepts: anything that caches tokenURI and refreshes on ERC-4906 keeps the old expiry after a renewal.
    it("token-3: a renewal changes tokenURI but emits only Purchased, with no ERC-4906 signal", async function () {
      const { alice, pass, buy } = await loadFixture(fixture);
      await buy(alice.address);
      const before = await pass.tokenURI(1);
      const { logs } = await buy(alice.address);
      expect(await pass.tokenURI(1)).to.not.equal(before);
      expect(logs.map((log) => log.topics[0])).to.deep.equal([pass.interface.getEvent("Purchased").topicHash]);
      expect(await pass.supportsInterface("0x49064906")).to.equal(false);
    });

    // Accepts: a sold count has to come from the logs or from raw storage.
    it("token-4: there is no totalSupply; the number of passes is only in the upper bits of storage slot 6", async function () {
      const { payout, alice, bob, carol, pass, buy, abi } = await loadFixture(fixture);
      for (const holder of [alice, bob, carol, alice]) await buy(holder.address); // three holders, one renewal
      expect(abi.getFunction("totalSupply")).to.equal(null);
      const slot = BigInt(await ethers.provider.getStorage(pass.target, 6));
      expect(slot >> 160n).to.equal(3n);
      expect(ethers.getAddress(ethers.toBeHex(slot & (2n ** 160n - 1n), 20))).to.equal(await pass.payout());
      expect(await pass.payout()).to.equal(payout.address);
    });
  });

  // These run the real scripts/deploy.ts in a child process on an empty in-process chain with a mock feed at the
  // mainnet feed address (scripts/tests/deploy-on-mock-feed.ts). The child gets none of this process's environment
  // and a dotenv file of its own, so it never reads a real .env or a deployer key.
  describe("deploy script", function () {
    const NO_CODE = "0x935B8Ecf1BfBe90155934C0E38b16041F56D0bD5";
    const RECORD = path.join(ROOT, "deployments", "5chan-pass-hardhat.json");
    const outputs = [RECORD, RECORD.replace(".json", ".args.js")];
    let kept: (Buffer | undefined)[];
    let hadDir: boolean;

    // The script writes to deployments/ of this checkout. Put back what a `yarn deploy:fork` left there.
    beforeEach(function () {
      hadDir = fs.existsSync(path.dirname(RECORD));
      kept = outputs.map((file) => (fs.existsSync(file) ? fs.readFileSync(file) : undefined));
      outputs.forEach((file) => fs.rmSync(file, { force: true }));
    });

    afterEach(function () {
      outputs.forEach((file, i) => (kept[i] ? fs.writeFileSync(file, kept[i]!) : fs.rmSync(file, { force: true })));
      if (!hadDir && fs.existsSync(path.dirname(RECORD))) fs.rmdirSync(path.dirname(RECORD));
    });

    function deploy(env: Record<string, string>, dotenv = "") {
      const dotenvFile = path.join(dir, "test.env");
      fs.writeFileSync(dotenvFile, dotenv);
      const child = spawnSync(
        process.execPath,
        [
          require.resolve("hardhat/internal/cli/cli.js"),
          "run",
          "--no-compile",
          "--network",
          "hardhat",
          path.join(ROOT, "scripts", "tests", "deploy-on-mock-feed.ts"),
        ],
        {
          cwd: ROOT,
          encoding: "utf8",
          env: {
            PATH: process.env.PATH,
            HOME: process.env.HOME,
            DOTENV_CONFIG_PATH: dotenvFile,
            DEPLOYMENT: "5chan-pass",
            PAYOUT_ADDRESS: NO_CODE,
            ...env,
          },
        },
      );
      const out = child.stdout + child.stderr;
      return { out, status: child.status, line: (label: string) => out.split("\n").find((l) => l.startsWith(label)) };
    }
    const okChecks = (out: string) => out.split("\n").filter((l) => /^check .* ok$/.test(l)).length;

    // Accepts: a payout that is not the Safe on this network looks almost the same in the output as the Safe, and
    // the rehearsal's purchase succeeds because an address without code takes any ETH.
    it("money-2: a payout with no code on the network passes the dry run and the rehearsal with no warning", function () {
      const dry = deploy({ DRY_RUN: "1" });
      expect(dry.status, dry.out).to.equal(0);
      expect(dry.line("payout")).to.equal(`payout          ${NO_CODE}`);
      expect(dry.out).to.not.match(/warning/i);

      const live = deploy({ DRY_RUN: "0" });
      expect(live.status, live.out).to.equal(0);
      expect(live.out).to.not.match(/warning/i);
      expect(okChecks(live.out)).to.equal(8);
      expect(live.line("smoke purchase")).to.match(/balanceOf\(holder\) = 1$/);
    });

    // Accepts: the smoke purchase is what catches this, and it runs only on a local network and only after deploying.
    it("money-2: a payout that rejects ETH passes the dry run and every post-deploy check", function () {
      const PAYOUT_ADDRESS = NETWORKS.mainnet.priceFeed; // a contract without a receive function
      const dry = deploy({ DRY_RUN: "1", PAYOUT_ADDRESS });
      expect(dry.status, dry.out).to.equal(0);
      expect(dry.line("payout")).to.equal(`payout          ${PAYOUT_ADDRESS}  (a contract: it must accept plain ETH transfers)`);
      expect(dry.out).to.not.match(/warning/i);

      const live = deploy({ DRY_RUN: "0", PAYOUT_ADDRESS });
      expect(okChecks(live.out)).to.equal(8);
      expect(live.status).to.equal(1);
      expect(live.out).to.include("PayoutFailed()");
    });

    // Accepts: the script deploys whatever is in the checkout. The operator has to know the commit and compare the
    // init code hash by hand; no check notices that sinceOf is missing.
    it("deploy-1: a MintPass build without sinceOf passes every post-deploy check, and no commit is reported", function () {
      const reviewed = deploy({ DRY_RUN: "0" });
      const other = deploy({ DRY_RUN: "0", TEST_WITHOUT_SINCE_OF: "1" });
      for (const { out, status } of [reviewed, other]) {
        expect(status, out).to.equal(0);
        expect(okChecks(out)).to.equal(8);
        expect(out).to.not.match(/commit|dirty|sinceOf/i);
      }
      const record = JSON.parse(fs.readFileSync(RECORD, "utf8"));
      expect(Object.keys(record).filter((key) => /commit|hash|code/i.test(key))).to.deep.equal(["txHash"]);
      // The one line that tells the two apart. (The transaction hash follows from it, and the smoke purchase
      // buys for a random address, whose zero bytes change the gas.)
      const strip = (out: string) => out.replace(/^(init code hash|tx  |smoke purchase) .*$/gm, "");
      expect(other.line("init code hash")).to.not.equal(reviewed.line("init code hash"));
      expect(strip(other.out)).to.equal(strip(reviewed.out));
    });

    // Accepts: the documented dry-run command does not set DRY_RUN, so a DRY_RUN=0 left in .env makes it live.
    it("deploy-2: DRY_RUN=0 in .env turns the documented dry-run command into a live deploy", function () {
      const template = deploy({}, "DRY_RUN=1\n"); // as .env.example ships it
      expect(template.line("mode")).to.equal("mode            DRY RUN (nothing will be sent)");
      expect(fs.existsSync(RECORD)).to.equal(false);

      const live = deploy({}, "DRY_RUN=0\n");
      expect(live.status, live.out).to.equal(0);
      expect(live.line("mode")).to.equal("mode            LIVE");
      expect(JSON.parse(fs.readFileSync(RECORD, "utf8")).status).to.equal("deployed");

      // On the command line it would win over .env.
      expect(deploy({ DRY_RUN: "1" }, "DRY_RUN=0\n").line("mode")).to.include("DRY RUN");
    });

    // Accepts: the balance check only warns. What the operator then has to do to clear the record is in
    // test/deploy-record.test.ts ("keeps the record when sending the deploy fails").
    it("deploy-5: an underfunded deployer gets a warning, then a failed send and a broadcasting record", function () {
      const { out, status } = deploy({ DRY_RUN: "0", TEST_DEPLOYER_BALANCE_WEI: "1" });
      expect(status).to.equal(1);
      const warning = out.indexOf("WARNING: deployer balance 0.000000000000000001 ETH may not cover the deploy");
      const saved = out.indexOf("record          deployments/5chan-pass-hardhat.json (before sending");
      const failed = out.indexOf("doesn't have enough funds");
      expect(warning, out).to.be.greaterThan(-1);
      expect(saved).to.be.greaterThan(warning);
      expect(failed).to.be.greaterThan(saved);
      expect(JSON.parse(fs.readFileSync(RECORD, "utf8")).status).to.equal("broadcasting");
    });
  });

  // Accepts: "refuses to deploy the same pass twice" holds inside one checkout, while the record file exists.
  it("deploy-4: a second checkout has no record and deploys the same pass again", async function () {
    const snapshot = await network.provider.send("evm_snapshot");
    try {
      const [deployer, payout] = await ethers.getSigners();
      const feed = await ethers.deployContract("MockAggregator", [8, 2500n * 10n ** 8n]);
      const factory = await ethers.getContractFactory("MintPass");
      // scripts/deploy.ts keeps the record in deployments/ next to itself, so each checkout has its own.
      const run = async (checkout: string) => {
        const file = path.join(dir, checkout, "deployments", "5chan-pass-mainnet.json");
        fs.mkdirSync(path.dirname(file), { recursive: true });
        refuseExistingRecord(file);
        return deployAndRecord({
          file,
          factory,
          args: ["5chan Pass", "5PASS", payout.address, feed.target, 7200, [{ duration: 365 * 86400, priceUsdCents: 3000 }]],
          deployer,
          confirmations: 1,
          fields: { contract: "MintPass", deployment: "5chan-pass", network: "mainnet", chainId: 1 },
          log: () => {},
        });
      };
      const first = await run("a");
      await expect(run("a")).to.be.rejectedWith("already deployed on mainnet");
      const second = await run("b");
      expect(second.address).to.not.equal(first.address);
      for (const { address } of [first, second]) {
        expect(await (await ethers.getContractAt("MintPass", address)).name()).to.equal("5chan Pass");
      }
    } finally {
      await network.provider.send("evm_revert", [snapshot]);
    }
  });

  // Accepts: the rehearsal and the fork test use the public default RPC unless the variable is exported in the
  // shell. The script line is expanded before Hardhat loads .env, and dotenv keeps a value that is already set.
  // `sh` stands in for Yarn's own shell here, which expands ${A:-B} the same way.
  for (const [script, variable] of [
    ["deploy:fork", "FORK_URL"],
    ["test:fork", "FORK_TEST_RPC_URL"],
  ]) {
    it(`deploy-11: yarn ${script} ignores the RPC URLs set in .env`, function () {
      const line = JSON.parse(fs.readFileSync(path.join(ROOT, "package.json"), "utf8")).scripts[script];
      const dotenvFile = path.join(dir, "test.env");
      fs.writeFileSync(dotenvFile, `MAINNET_RPC_URL=https://mainnet.example\n${variable}=https://fork.example\n`);
      // A `hardhat` that loads .env the way hardhat.config.ts does and prints what it ends up with.
      const dotenvModule = JSON.stringify(require.resolve("dotenv/config"));
      fs.writeFileSync(
        path.join(dir, "hardhat"),
        `#!${process.execPath}\nrequire(${dotenvModule});\nconsole.log(process.env.${variable}, process.env.MAINNET_RPC_URL);\n`,
        { mode: 0o755 },
      );
      const run = (env: Record<string, string>) => {
        const child = spawnSync("/bin/sh", ["-c", line], {
          encoding: "utf8",
          env: { PATH: dir, DOTENV_CONFIG_PATH: dotenvFile, ...env },
        });
        expect(child.status, child.stderr).to.equal(0);
        return child.stdout.trim();
      };
      expect(run({})).to.equal("https://ethereum-rpc.publicnode.com https://mainnet.example");
      expect(run({ MAINNET_RPC_URL: "https://shell.example" })).to.equal("https://shell.example https://shell.example");
    });
  }
});
