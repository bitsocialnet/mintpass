/**
 * Runs the real, unmodified scripts/deploy.ts on Hardhat's empty in-process chain, with a mock feed at the
 * mainnet feed address, so its behaviour can be tested offline. Started as a child process by
 * test/findings.test.ts: `hardhat run --network hardhat scripts/tests/deploy-on-mock-feed.ts`.
 *
 *   TEST_DEPLOYER_BALANCE_WEI  sets the deployer's balance first
 *   TEST_WITHOUT_SINCE_OF=1    makes the script deploy a MintPass build that has no sinceOf(address)
 */
import { artifacts, ethers, network } from "hardhat";
import { setBalance, setCode, setStorageAt } from "@nomicfoundation/hardhat-network-helpers";
import { NETWORKS } from "../../deploy/config";

async function main() {
  if (network.name !== "hardhat") throw new Error("only for the in-process network");

  const address = NETWORKS.mainnet.priceFeed;
  await setCode(address, (await artifacts.readArtifact("MockAggregator")).deployedBytecode);
  const feed = await ethers.getContractAt("MockAggregator", address);
  await (await feed.setDecimals(8)).wait();
  // `description` is storage slot 1; a short string keeps twice its length in the last byte.
  const description = "ETH / USD";
  await setStorageAt(address, 1, BigInt(ethers.encodeBytes32String(description)) + BigInt(description.length * 2));
  await (await feed.setAnswer(2500n * 10n ** 8n)).wait();

  if (process.env.TEST_DEPLOYER_BALANCE_WEI) {
    await setBalance((await ethers.getSigners())[0].address, BigInt(process.env.TEST_DEPLOYER_BALANCE_WEI));
  }

  if (process.env.TEST_WITHOUT_SINCE_OF === "1") {
    // Renaming the selector in the dispatcher is the smallest build that differs from the reviewed one:
    // every other function is untouched and a call to sinceOf(address) reverts.
    const artifact = await artifacts.readArtifact("MintPass");
    const selector = ethers.id("sinceOf(address)").slice(2, 10);
    const push = `63${selector}`; // PUSH4 <selector>
    if (artifact.bytecode.split(push).length !== 2) throw new Error("expected sinceOf's selector exactly once");
    const renamed = (BigInt(`0x${selector}`) + 1n).toString(16).padStart(8, "0");
    artifact.bytecode = artifact.bytecode.replace(push, `63${renamed}`);
    const readArtifact = artifacts.readArtifact.bind(artifacts);
    artifacts.readArtifact = async (name: string) => (name === "MintPass" ? artifact : readArtifact(name));
  }

  await import("../deploy");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
