import { fileURLToPath } from "node:url";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

export default defineConfig(({ command }) => ({
  plugins: [react(), tailwindcss()],
  // Sample JSON for `npm run dev` only. A build ships no data: the lab writes it.
  publicDir: command === "serve" ? "sample" : false,
  // Never inline assets: the CSP (default-src 'self') blocks data: URIs.
  build: { assetsInlineLimit: 0 },
  resolve: { alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) } },
}));
