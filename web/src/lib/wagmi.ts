import { getDefaultConfig } from "@rainbow-me/rainbowkit";
import { http } from "wagmi";
import { anvil, unichainSepolia } from "wagmi/chains";

// Local Anvil first, then Unichain Sepolia (08: nothing goes to testnet before
// the full demo runs locally). The WalletConnect id only matters for mobile
// wallets; injected wallets work without it.
export const wagmiConfig = getDefaultConfig({
  appName: "SUMO",
  projectId: process.env.NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID || "sumo-local",
  chains: [anvil, unichainSepolia],
  transports: {
    [anvil.id]: http(),
    // The public endpoint rate-limits by IP; a dedicated RPC can be set with
    // NEXT_PUBLIC_RPC_URL. Batching groups the page's calls into fewer requests.
    [unichainSepolia.id]: http(process.env.NEXT_PUBLIC_RPC_URL || undefined, { batch: true }),
  },
  ssr: true,
});
