// `pnpm demo:local`: the whole demo on this machine. Starts Anvil with 1s
// blocks, deploys SUMO, syncs ABIs and addresses, then runs the web app.
// Ctrl-C stops everything.
import { spawn, spawnSync } from "node:child_process";

const RPC = "http://127.0.0.1:8545";
// Anvil's public test key (account 0). Local only.
const ANVIL_KEY = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80";

const run = (cmd, args) => {
  const result = spawnSync(cmd, args, { stdio: "inherit" });
  if (result.status !== 0) process.exit(result.status ?? 1);
};

const anvil = spawn("anvil", ["--block-time", "1", "--silent"], { stdio: "inherit" });
const stop = () => {
  anvil.kill();
  process.exit(0);
};
process.on("SIGINT", stop);
process.on("SIGTERM", stop);

for (let i = 0; i < 40; i++) {
  const ready = spawnSync("cast", ["chain-id", "--rpc-url", RPC], { stdio: "ignore" });
  if (ready.status === 0) break;
  await new Promise((resolve) => setTimeout(resolve, 250));
}

run("forge", [
  "script", "contracts/script/DeployLocal.s.sol",
  "--root", "contracts", "--rpc-url", RPC, "--broadcast", "--private-key", ANVIL_KEY, "--silent",
]);
run("node", ["scripts/abi-sync.mjs"]);

console.log("\nSUMO local demo: http://localhost:3000 (Anvil account 1 is the presenter)\n");
const web = spawn("pnpm", ["--filter", "web", "dev"], {
  stdio: "inherit",
  env: { ...process.env, NEXT_PUBLIC_CHAIN_ID: "31337", BOT_RPC_URL: RPC },
});
web.on("exit", stop);
