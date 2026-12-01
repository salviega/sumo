// `pnpm demo:bots [--question <id>] [--delay <ms>]`: the same script the
// Start button runs, from a terminal. Defaults to the latest question.
import { createPublicClient, formatUnits, http } from "viem";

import { getDeployment, sumoDemoFactoryAbi } from "./artifacts.js";
import { runDemo, type DemoEvent } from "./run.js";

const flag = (name: string) => {
  const index = process.argv.indexOf(`--${name}`);
  return index === -1 ? undefined : process.argv[index + 1];
};

const chainId = Number(process.env.NEXT_PUBLIC_CHAIN_ID ?? 31337);
const rpcUrl = process.env.BOT_RPC_URL ?? "http://127.0.0.1:8545";
const stepDelayMs = Number(flag("delay") ?? 0);

const usdc = (value: bigint) => Number(formatUnits(value, 6)).toFixed(2);
const price = (value: bigint) => Number(formatUnits(value, 18)).toFixed(3);

async function latestQuestion(): Promise<bigint> {
  const client = createPublicClient({ transport: http(rpcUrl) });
  const count = await client.readContract({
    address: getDeployment(chainId).factory,
    abi: sumoDemoFactoryAbi,
    functionName: "questionCount",
  });
  if (count === 0n) throw new Error("No question yet. Create one first.");
  return count - 1n;
}

function log(event: DemoEvent) {
  switch (event.type) {
    case "setup":
      console.log("Bots minting test USDC and approving the router...");
      break;
    case "trade":
      console.log(
        `#${event.index} ${event.step.phase.padEnd(5)} bought ${event.step.side.toUpperCase()} with ${usdc(event.step.usdcIn)} USDC · ${event.pair}`,
      );
      break;
    case "skip":
      console.log(`#${event.index} skipped on ${event.pair}: ${event.reason}`);
      break;
    case "arbitrage":
      if (event.gained > 0n) console.log(`   arbitrage took ${usdc(event.gained)} USDC from ${event.pair} LPs`);
      break;
    case "done": {
      const { sumo, plain } = event.summary;
      console.log("\n               SUMO        plain");
      console.log(`YES / NO       ${price(sumo.pYes)}/${price(sumo.pNo)}  ${price(plain.pYes)}/${price(plain.pNo)}`);
      console.log(`taken by arb   ${usdc(sumo.taken).padStart(8)}    ${usdc(plain.taken).padStart(8)}`);
      console.log(`LP if YES wins ${usdc(sumo.ifYes).padStart(8)}    ${usdc(plain.ifYes).padStart(8)}`);
      break;
    }
  }
}

const questionFlag = flag("question");
const questionId = questionFlag === undefined ? await latestQuestion() : BigInt(questionFlag);
console.log(`SUMO demo · chain ${chainId} · question ${questionId}`);
await runDemo({ chainId, rpcUrl, questionId, mnemonic: process.env.BOT_MNEMONIC, stepDelayMs, onEvent: log });
