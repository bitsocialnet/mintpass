// Derives every contest of a directory criteria manifest with @bitsocial/pubsub-voting and prints
// what the launch status table checks: how many contests, whether their ids are unique and match
// the app's pattern, which chain and bucket sizes they count in, and the gate contract.
//
//   node scripts/launch/derive-criteria.mjs <pubsub-voting dist/index.js> <manifest.jsonc> [contestIdRegex]
//
// The library is passed as a path so this repository does not depend on it: use the copy an app
// has installed, for example node_modules/@bitsocial/pubsub-voting/dist/index.js of a 5chan checkout.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const [lib, file, pattern] = process.argv.slice(2);
if (!lib || !file) {
  console.error("usage: node scripts/launch/derive-criteria.mjs <pubsub-voting dist/index.js> <manifest.jsonc> [contestIdRegex]");
  process.exit(2);
}
const { deriveDirectoryCriteria } = await import(pathToFileURL(lib).href);
// The manifests are .jsonc but carry no comments today; JSON.parse fails loudly if that changes.
const manifest = JSON.parse(readFileSync(file, "utf8"));
const criteria = deriveDirectoryCriteria(manifest);
const ids = criteria.map((c) => c.contestId);
const re = pattern ? new RegExp(pattern) : undefined;
const gates = [...new Set(criteria.map((c) => JSON.stringify(c.gate)))];

const result = {
  contests: criteria.length,
  uniqueIds: new Set(ids).size,
  idsNotMatchingPattern: re ? ids.filter((id) => !re.test(id)) : "no pattern given",
  bucketChainId: [...new Set(criteria.map((c) => c.bucketChainId))],
  blocksPerBucket: [...new Set(criteria.map((c) => c.blocksPerBucket))],
  voteExpiryBuckets: [...new Set(criteria.map((c) => c.voteExpiryBuckets))],
  distinctGates: gates.map((g) => JSON.parse(g)),
  firstContestId: ids[0],
};
console.log(JSON.stringify(result, null, 1));

const ok =
  result.contests > 0 &&
  result.uniqueIds === result.contests &&
  (!re || result.idsNotMatchingPattern.length === 0) &&
  result.bucketChainId.length === 1 &&
  result.blocksPerBucket.length === 1 &&
  result.voteExpiryBuckets.length === 1;
if (!ok) {
  console.error("FAILED: contests are missing, ids repeat or do not match, or chain and bucket values differ between contests");
  process.exit(1);
}
