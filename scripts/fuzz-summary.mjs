/**
 * Adds up what the invariant handler did over a whole campaign and fails if the campaign could
 * have passed without testing anything. Reads the per-run summaries the invariant test writes when
 * FUZZ_SUMMARY=1 (`yarn test:fuzz` runs the suite and then this).
 */
import { readFileSync } from "node:fs";

const file = process.argv[2] ?? "cache_forge/handler-summary.txt";
const handler = JSON.parse(readFileSync("out/MintPassHandler.sol/MintPassHandler.json", "utf8"));
// Field names come from the handler's ABI, so this cannot drift from the Solidity struct.
const fields = handler.abi
  .find((entry) => entry.type === "function" && entry.name === "summary")
  .outputs[0].components.map((component) => component.name);

// forge runs `afterInvariant` once more at the end, for a run it has already reported, to collect
// that run's logs: the last line repeats an earlier one. Only that line is dropped. Two different
// runs can end with equal counters, so equal lines anywhere else are both counted.
const written = readFileSync(file, "utf8").split("\n").filter(Boolean);
const lines = written.indexOf(written.at(-1)) < written.length - 1 ? written.slice(0, -1) : written;
const runs = lines.map((line) => {
  const words = line.slice(2).match(/.{64}/g).map((word) => BigInt(`0x${word}`));
  if (words.length !== fields.length) throw new Error(`expected ${fields.length} fields, got ${words.length}`);
  return Object.fromEntries(fields.map((name, i) => [name, words[i]]));
});
if (runs.length === 0) throw new Error(`no summaries in ${file}`);

const total = Object.fromEntries(fields.map((name) => [name, runs.reduce((sum, run) => sum + run[name], 0n)]));
const rows = fields.map((name) => {
  const values = runs.map((run) => run[name]);
  const min = values.reduce((a, b) => (b < a ? b : a));
  const max = values.reduce((a, b) => (b > a ? b : a));
  return [name, total[name], min, max].map(String);
});
rows.unshift(["", "total", "min/run", "max/run"]);

const widths = rows[0].map((_, column) => Math.max(...rows.map((row) => row[column].length)));
console.log(`handler summary over ${runs.length} runs`);
for (const row of rows) {
  console.log(row.map((cell, column) => (column === 0 ? cell.padEnd(widths[0]) : cell.padStart(widths[column]))).join("  "));
}

const problems = [];

// Over the campaign, everything the handler can do or provoke must have happened.
for (const name of fields) {
  if (total[name] === 0n) problems.push(`"${name}" never happened in the whole campaign`);
}
if (total.purchases <= total.purchasesReverted) {
  problems.push(`fewer purchases succeeded (${total.purchases}) than reverted (${total.purchasesReverted})`);
}

// Every full-length run must have sold, renewed, expired and rotated. Each floor is far below
// what a run produces (see the min/run column). Shorter runs (a lowered depth, or the replay of a
// stored failure) are not held to them.
const floors = { purchases: 20n, mints: 5n, renewals: 1n, restarts: 1n, gifts: 1n, refunds: 1n, expiries: 1n, payoutChanges: 1n };
const fullRuns = runs.filter((run) => run.calls >= 400n);
if (fullRuns.length === 0) problems.push("no run made 400 handler calls");
for (const [name, floor] of Object.entries(floors)) {
  const short = fullRuns.filter((run) => run[name] < floor).length;
  if (short > 0) problems.push(`${short} of ${fullRuns.length} full runs had fewer than ${floor} "${name}"`);
}
const moves = fullRuns.filter((run) => run.transferAttempts + run.approvalAttempts + run.burnAttempts === 0n).length;
if (moves > 0) problems.push(`${moves} of ${fullRuns.length} full runs never tried to move, approve or burn a token`);

if (problems.length > 0) {
  console.error(`\nThe invariant campaign did too little to count as a test:\n- ${problems.join("\n- ")}`);
  process.exitCode = 1;
} else {
  console.log(`\nok: all ${fullRuns.length} full runs sold, renewed, expired and rotated; every counter above is non-zero`);
}
