"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import { useEffect, useState } from "react";
import { parseEventLogs } from "viem";
import { useAccount, useSwitchChain, useWaitForTransactionReceipt, useWriteContract } from "wagmi";

import { sumoDemoFactoryAbi } from "bots/artifacts";
import { chainId, chainName, deployment } from "@/lib/chain";

const DEFAULT_QUESTION = "Will the Fed cut rates in December?";
const CLOSE_OPTIONS = [10, 15, 30];

/** The demo's only signature (spec 04 §4.1, 07 §7). */
export function CreateQuestion({ onCreated }: { onCreated: (id: bigint) => void }) {
  const { isConnected, chainId: walletChain } = useAccount();
  const { switchChain, isPending: switching } = useSwitchChain();
  const [text, setText] = useState(DEFAULT_QUESTION);
  const [minutes, setMinutes] = useState(15);
  const write = useWriteContract();
  const receipt = useWaitForTransactionReceipt({ hash: write.data, chainId });

  useEffect(() => {
    if (!receipt.data) return;
    const [created] = parseEventLogs({ abi: sumoDemoFactoryAbi, eventName: "QuestionCreated", logs: receipt.data.logs });
    if (created) onCreated(created.args.id);
  }, [receipt.data, onCreated]);

  const trimmed = text.trim();
  const busy = write.isPending || receipt.isLoading;

  return (
    <section aria-labelledby="create-title" className="flex flex-col gap-5 border border-line p-5 sm:p-6">
      <header className="flex flex-col gap-1">
        <h2 id="create-title" className="font-display text-2xl font-bold">
          Create the question
        </h2>
        <p className="text-soft">
          One signature sets up the whole demo. After that, bots do the trading and you only press Start.
        </p>
      </header>

      <label className="flex flex-col gap-2">
        <span className="font-semibold">Question</span>
        <input
          value={text}
          onChange={(event) => setText(event.target.value)}
          maxLength={120}
          className="min-h-11 border border-ink bg-paper px-3 text-lg"
        />
      </label>

      <fieldset className="flex flex-col gap-2">
        <legend className="mb-2 font-semibold">Closes in</legend>
        <div className="flex flex-wrap gap-2">
          {CLOSE_OPTIONS.map((option) => (
            <label
              key={option}
              className={`flex min-h-11 cursor-pointer items-center border px-4 tabular-nums ${minutes === option ? "border-ink border-2 font-semibold" : "border-line"}`}
            >
              <input
                type="radio"
                name="closes-in"
                value={option}
                checked={minutes === option}
                onChange={() => setMinutes(option)}
                className="sr-only"
              />
              {option} minutes
            </label>
          ))}
        </div>
        <p className="text-sm text-soft">The fee starts rising 10 minutes before the question closes.</p>
      </fieldset>

      <div className="border-l-4 border-ink bg-ink/5 p-4 text-sm">
        <p className="font-semibold">What this signature does</p>
        <ul className="mt-2 flex list-disc flex-col gap-1 pl-5">
          <li>Creates the question on a test market, a SUMO pair and a plain pair.</li>
          <li>Funds each pair with 2,000.00 test USDC at YES 0.50 · NO 0.50. None of your USDC is used; you only pay gas.</li>
          <li>Fixes the fee curve: 0.30% rising to 5.00%. It can&apos;t be changed later.</li>
        </ul>
        <p className="mt-2 font-semibold">Not reversible once confirmed.</p>
      </div>

      {!isConnected ? (
        <div className="flex flex-col items-start gap-2">
          <ConnectButton label="Connect wallet to create a question" />
        </div>
      ) : walletChain !== chainId ? (
        <button
          type="button"
          onClick={() => switchChain({ chainId })}
          disabled={switching}
          className="min-h-11 self-start bg-ink px-5 font-semibold text-paper"
        >
          {switching ? "Switching…" : `Switch to ${chainName}`}
        </button>
      ) : (
        <button
          type="button"
          disabled={busy || trimmed.length === 0}
          onClick={() =>
            write.writeContract({
              chainId,
              address: deployment.factory,
              abi: sumoDemoFactoryAbi,
              functionName: "createQuestion",
              args: [trimmed, BigInt(minutes * 60)],
            })
          }
          className="min-h-11 self-start bg-accent px-6 text-lg font-bold text-paper disabled:opacity-60"
        >
          {write.isPending ? "Confirm in your wallet…" : receipt.isLoading ? "Creating the question…" : "Create question"}
        </button>
      )}

      <p aria-live="polite" className="text-sm">
        {trimmed.length === 0 && "Write a question to create it."}
        {write.error && `Nothing was signed: ${write.error.message.split("\n")[0]}`}
        {receipt.error && `The transaction didn't go through: ${receipt.error.message.split("\n")[0]}. Nothing changed.`}
      </p>
    </section>
  );
}
