import { defineConfig } from "vite";
import { configDefaults } from "vitest/config";
import { tanstackStart } from "@tanstack/react-start/plugin/vite";
import viteReact from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";
import { nitro } from "nitro/vite";
import { visualizer } from "rollup-plugin-visualizer";
import { svgSpritePlugin } from "./vite-plugin-svg-sprite";

export default defineConfig({
  server: {
    host: "0.0.0.0",
    port: 3000,
  },
  resolve: {
    tsconfigPaths: true,
  },
  environments: {
    client: {
      build: {
        rolldownOptions: {
          plugins: [
            visualizer({
              filename: ".output/stats/client.html",
              gzipSize: true,
            }),
          ],
        },
      },
    },
    ssr: {
      build: {
        rolldownOptions: {
          plugins: [
            visualizer({
              filename: ".output/stats/ssr.html",
              gzipSize: true,
            }),
          ],
        },
      },
    },
    nitro: {
      build: {
        rolldownOptions: {
          plugins: [
            visualizer({
              filename: ".output/stats/server.html",
              gzipSize: true,
            }),
          ],
        },
      },
    },
  },
  plugins: [
    svgSpritePlugin(),
    tailwindcss(),
    tanstackStart({
      router: {
        semicolons: true,
        quoteStyle: "double",
      },
    }),
    nitro({
      compressPublicAssets: true,
      traceDeps: ["pg", "@google-cloud/translate", "@googleapis/sheets"],
      inlineDynamicImports: true,
    }),
    viteReact(),
  ],
  test: {
    projects: [
      {
        extends: true,
        test: {
          name: "unit (server)",
          environment: "node",
          include: ["**/*.unit.ts"],
          exclude: [...configDefaults.exclude, "**/*.client.unit.ts"],
          setupFiles: ["./tests/vitest/testSetup.ts"],
          mockReset: true,
        },
      },
      {
        extends: true,
        test: {
          name: "unit (client)",
          environment: "jsdom",
          include: ["**/*.client.unit.{ts,tsx}"],
          setupFiles: ["./tests/vitest/testSetup.ts"],
          globalSetup: ["./tests/vitest/tzSetup.ts"],
          mockReset: true,
        },
      },
      {
        extends: true,
        test: {
          name: "integration (server)",
          environment: "node",
          include: ["**/*.test.ts"],
          setupFiles: ["./tests/vitest/testSetup.ts"],
          globalSetup: ["./tests/vitest/dbSetup.ts"],
          mockReset: true,
        },
      },
    ],
  },
});
