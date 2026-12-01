import { getDeployment } from "bots/artifacts";

/** 31337 (Anvil) locally; 1301 (Unichain Sepolia) once deployed there. */
export const chainId = Number(process.env.NEXT_PUBLIC_CHAIN_ID ?? 31337);
export const deployment = getDeployment(chainId);
export const isLocal = chainId === 31337;
export const chainName = isLocal ? "Anvil (local)" : "Unichain Sepolia";
