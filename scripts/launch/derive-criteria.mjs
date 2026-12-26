// Derives every contest of a directory criteria manifest with @bitsocial/pubsub-voting and prints
// what the launch status table checks: how many contests, whether their ids are unique and match
// the app's pattern, which chain and bucket sizes they count in, and the gate contract. It fails if
// contests are gated by more than one contract, also when one gate combines two, and, when a contract
// is given as the fourth argument, if the gate is another one. Use that after a deployed pass has
// replaced the placeholder.
//
//   node scripts/launch/derive-criteria.mjs <pubsub-voting dist/index.js> <manifest.jsonc> [contestIdRegex] [gateContract]
//
// Pass '' as the pattern to give a gate contract without one.
//
// The library is passed as a path so this repository does not depend on it: use the copy an app
// has installed, for example node_modules/@bitsocial/pubsub-voting/dist/index.js of a 5chan checkout.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const [lib, file, pattern, expectedGate] = process.argv.slice(2);
if (!lib || !file) {
  console.error("usage: node scripts/launch/derive-criteria.mjs <pubsub-voting dist/index.js> <manifest.jsonc> [contestIdRegex] [gateContract]");
  process.exit(2);
}
const { deriveDirectoryCriteria } = await import(pathToFileURL(lib).href);
// The manifests are .jsonc but carry no comments today; JSON.parse fails loudly if that changes.
const manifest = JSON.parse(readFileSync(file, "utf8"));
const criteria = deriveDirectoryCriteria(manifest);
const ids = criteria.map((c) => c.contestId);
const re = pattern ? new RegExp(pattern) : undefined;
const gates = [...new Set(criteria.map((c) => JSON.stringify(c.gate)))];
// A gate can combine rules with `all` and `any`, so one gate can still name two contracts.
const contractsOf = (node) =>
  node && typeof node === "object"
    ? Object.entries(node).flatMap(([key, value]) => (key === "contract" && typeof value === "string" ? [value.toLowerCase()] : contractsOf(value)))
    : [];
const gateContracts = gates.flatMap((gate) => contractsOf(JSON.parse(gate)));

const result = {
  contests: criteria.length,
  uniqueIds: new Set(ids).size,
  idsNotMatchingPattern: re ? ids.filter((id) => !re.test(id)) : "no pattern given",
  bucketChainId: [...new Set(criteria.map((c) => c.bucketChainId))],
  blocksPerBucket: [...new Set(criteria.map((c) => c.blocksPerBucket))],
  voteExpiryBuckets: [...new Set(criteria.map((c) => c.voteExpiryBuckets))],
  distinctGates: gates.map((g) => JSON.parse(g)),
  gateContracts,
  gateIsExpectedContract: expectedGate ? gateContracts.length === 1 && gateContracts[0] === expectedGate.toLowerCase() : "no contract given",
  firstContestId: ids[0],
};
console.log(JSON.stringify(result, null, 1));

const ok =
  result.contests > 0 &&
  result.uniqueIds === result.contests &&
  (!re || result.idsNotMatchingPattern.length === 0) &&
  result.bucketChainId.length === 1 &&
  result.blocksPerBucket.length === 1 &&
  result.voteExpiryBuckets.length === 1 &&
  result.distinctGates.length === 1 &&
  result.gateContracts.length === 1 &&
  result.gateIsExpectedContract !== false;
if (!ok) {
  console.error("FAILED: contests are missing, ids repeat or do not match, chain, bucket or gate values differ between contests, or the gate is not the given contract");
  process.exit(1);
}
