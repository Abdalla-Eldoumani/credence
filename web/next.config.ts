import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // Plain files, so any static host can serve it.
  output: "export",
  trailingSlash: true,
  // GitHub Pages serves this under /credence.
  basePath: process.env.NEXT_PUBLIC_BASE_PATH,
  agentRules: false,
  experimental: { agentUpgrade: false },
};

export default nextConfig;
