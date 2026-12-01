// Runs `forge coverage` and fails if line coverage of the files that carry
// SUMO's promises drops below the floor in AGENTS.md (ritual step 1).
import { execFileSync } from "node:child_process";

const FLOOR = 90;
const GUARDED = ["src/SumoHook.sol", "src/libraries/FeeCurve.sol"];

const report = execFileSync(
  "forge",
  ["coverage", "--root", "contracts", "--report", "summary", "--no-match-coverage", "(test|script|mocks)/"],
  { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] },
);
process.stdout.write(report);

let failed = false;
for (const file of GUARDED) {
  const row = report.split("\n").find((line) => line.includes(`| ${file} `));
  const match = row?.match(/\|\s*([\d.]+)%/);
  if (!match) {
    console.error(`coverage: no row for ${file}`);
    failed = true;
    continue;
  }
  const lines = Number(match[1]);
  if (lines < FLOOR) {
    console.error(`coverage: ${file} has ${lines}% line coverage, below ${FLOOR}%`);
    failed = true;
  }
}
process.exit(failed ? 1 : 0);
