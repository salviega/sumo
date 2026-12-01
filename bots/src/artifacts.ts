import type { Address } from "viem";

import { deployments } from "./generated/deployments.js";

export * from "./generated/abis.js";

export type Deployment = {
  chainId: number;
  startBlock: number;
  poolManager: Address;
  usdc: Address;
  hook: Address;
  router: Address;
  factory: Address;
  arbitrageur: Address;
};

export const supportedChainIds = Object.keys(deployments).map(Number);

export function getDeployment(chainId: number): Deployment {
  const deployment = (deployments as Record<number, Deployment | undefined>)[chainId];
  if (!deployment) throw new Error(`No SUMO deployment for chain ${chainId}. Run pnpm abi:sync after deploying.`);
  return deployment;
}
