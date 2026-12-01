// Entry point for `pnpm demo:bots --market <id>`. The demo script, the bots
// and the runner land in Phase 3 (spec/definicion/08_plan-de-trabajo.md).
const marketFlag = process.argv.indexOf("--market");
const market = marketFlag === -1 ? undefined : process.argv[marketFlag + 1];

console.log(`SUMO demo bots: not implemented yet (market: ${market ?? "none"})`);
