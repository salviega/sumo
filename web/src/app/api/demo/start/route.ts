import { after, NextResponse } from "next/server";
import { createPublicClient, http } from "viem";

import { getDeployment, sumoDemoFactoryAbi, sumoHookAbi } from "bots/artifacts";
import { ANVIL_MNEMONIC, runDemo } from "bots/run";

// The script takes under two minutes; leave room on Vercel's default limit.
export const maxDuration = 300;

type RunStatus = "running" | "done" | "failed";

const chainId = Number(process.env.NEXT_PUBLIC_CHAIN_ID ?? 31337);
const rpcUrl = process.env.BOT_RPC_URL ?? "http://127.0.0.1:8545";
// Bot keys exist only on the server, and only for test networks (05 §7).
const mnemonic = process.env.BOT_MNEMONIC ?? (chainId === 31337 ? ANVIL_MNEMONIC : undefined);

// One run at a time. The on-chain check below is what stops a second run of
// the same question; this only avoids two runs racing on one instance.
let running: string | undefined;
const runs = new Map<string, RunStatus>();

function parseQuestionId(value: unknown): bigint | undefined {
  if (typeof value !== "string" && typeof value !== "number") return undefined;
  if (!/^\d+$/.test(String(value))) return undefined;
  return BigInt(value);
}

async function swapCount(questionId: bigint): Promise<bigint> {
  const deployment = getDeployment(chainId);
  const client = createPublicClient({ transport: http(rpcUrl) });
  const question = await client.readContract({
    address: deployment.factory,
    abi: sumoDemoFactoryAbi,
    functionName: "question",
    args: [questionId],
  });
  const state = await client.readContract({
    address: deployment.hook,
    abi: sumoHookAbi,
    functionName: "pairState",
    args: [question.market],
  });
  return state.swapCount;
}

export async function POST(request: Request) {
  const body = (await request.json().catch(() => ({}))) as { questionId?: unknown };
  const questionId = parseQuestionId(body.questionId);
  if (questionId === undefined) {
    return NextResponse.json({ error: "Send the question number to run, for example { \"questionId\": 0 }." }, { status: 400 });
  }
  if (!mnemonic) {
    return NextResponse.json({ error: "The bots have no wallet configured on this server (BOT_MNEMONIC)." }, { status: 503 });
  }
  if (running !== undefined) {
    return NextResponse.json(
      { error: `The bots are still running question ${running}. Wait until they finish.` },
      { status: 409 },
    );
  }

  let trades: bigint;
  try {
    trades = await swapCount(questionId);
  } catch {
    return NextResponse.json({ error: `Question ${questionId} doesn't exist on this network.` }, { status: 404 });
  }
  if (trades > 0n) {
    return NextResponse.json(
      { error: "This question already ran. Create a new question to run the demo again." },
      { status: 409 },
    );
  }

  const key = questionId.toString();
  running = key;
  runs.set(key, "running");
  after(async () => {
    try {
      // On Anvil blocks come instantly, so pause to let the presenter talk;
      // on a public network each transaction already takes about a second.
      await runDemo({ chainId, rpcUrl, questionId, mnemonic, stepDelayMs: chainId === 31337 ? 1500 : 0 });
      runs.set(key, "done");
    } catch (error) {
      console.error(`demo run ${key} failed`, error);
      runs.set(key, "failed");
    } finally {
      running = undefined;
    }
  });

  return NextResponse.json({ status: "running" }, { status: 202 });
}

export async function GET(request: Request) {
  const questionId = parseQuestionId(new URL(request.url).searchParams.get("questionId") ?? undefined);
  if (questionId === undefined) return NextResponse.json({ error: "Missing questionId." }, { status: 400 });
  return NextResponse.json({ status: runs.get(questionId.toString()) ?? "unknown" });
}
