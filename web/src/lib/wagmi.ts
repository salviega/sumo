import { getDefaultConfig } from "@rainbow-me/rainbowkit";
import { anvil, unichainSepolia } from "wagmi/chains";

// Local Anvil first, then Unichain Sepolia (08: nothing goes to testnet before
// the full demo runs locally). The WalletConnect id only matters for mobile
// wallets; injected wallets work without it.
export const wagmiConfig = getDefaultConfig({
  appName: "SUMO",
  projectId: process.env.NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID || "sumo-local",
  chains: [anvil, unichainSepolia],
  ssr: true,
});
