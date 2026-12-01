import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // The bots package ships TypeScript; the demo route and screen import it.
  transpilePackages: ["bots"],
  cacheComponents: true,
  partialPrefetching: true,
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
