/**
 * Checks that Foundry tests the code Hardhat deploys: the MintPass bytecode of the two builds
 * must be identical apart from the metadata trailer (which hashes source paths, and those differ).
 *   yarn check:bytecode
 */
import { readFileSync } from "node:fs";

const hardhat = JSON.parse(readFileSync("artifacts/contracts/MintPass.sol/MintPass.json", "utf8"));
const foundry = JSON.parse(readFileSync("out/MintPass.sol/MintPass.json", "utf8"));

/** Splits off the CBOR metadata: its byte length is the last two bytes of the code. */
function split(hex) {
  const code = hex.replace(/^0x/, "");
  const metadataChars = (parseInt(code.slice(-4), 16) + 2) * 2;
  return { code: code.slice(0, -metadataChars), metadata: code.slice(-metadataChars) };
}

let ok = true;
for (const [label, a, b] of [
  ["deployed bytecode", hardhat.deployedBytecode, foundry.deployedBytecode.object],
  ["creation bytecode", hardhat.bytecode, foundry.bytecode.object],
]) {
  const [h, f] = [split(a), split(b)];
  const same = h.code.length > 0 && h.code === f.code;
  // The trailer ends with the compiler version, which must match too.
  const sameCompiler = h.metadata.slice(-16) === f.metadata.slice(-16);
  ok &&= same && sameCompiler;
  console.log(
    `${label}: hardhat ${h.code.length / 2} + ${h.metadata.length / 2} bytes, ` +
      `foundry ${f.code.length / 2} + ${f.metadata.length / 2} bytes (code + metadata): ` +
      `${same ? "code identical" : "CODE DIFFERS"}, ${sameCompiler ? "same compiler" : "COMPILER DIFFERS"}`,
  );
}

if (!ok) {
  console.error("Foundry does not build the bytecode Hardhat deploys. Compare foundry.toml with hardhat.config.ts.");
  process.exitCode = 1;
}
