import { cpSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig } from "vite";
import tsconfigPaths from "vite-tsconfig-paths";
import { nitro } from "nitro/vite";

const rootDir = fileURLToPath(new URL(".", import.meta.url));

// Both workers build from the same entry point tree (they share the job
// handler registry), but they target different runtimes: the light worker is
// an SQS-invoked Lambda handler and the heavy worker is a long-running ECS
// poller.
const workerEntryPoints = {
  light: "src/shared/jobs/bin/lambdaWorker.ts",
  heavy: "src/shared/jobs/bin/ecsWorker.ts",
} as const;

type WorkerName = keyof typeof workerEntryPoints;

const worker = process.env.WORKER as WorkerName | undefined;

if (worker !== "light" && worker !== "heavy") {
  throw new Error(
    "Set WORKER=light or WORKER=heavy to select which job worker to build.",
  );
}

export default defineConfig({
  plugins: [
    tsconfigPaths({ projectDiscovery: "lazy" }),
    nitro({
      entry: workerEntryPoints[worker],
      preset: worker === "light" ? "aws-lambda" : "node-server",
      output: {
        dir: join(
          rootDir,
          ".output",
          worker === "light" ? "job-worker-light" : "job-worker-heavy",
        ),
      },
      renderer: false,
      // A worker has a single entry point, so skip code splitting entirely.
      inlineDynamicImports: true,
      // nitro's default export conditions omit import/require/default, which
      // prevents nf3 from resolving packages that only expose an `exports`
      // map (pdfkit) and silently falls back to bundling them despite
      // traceDeps.
      exportConditions: ["import", "require", "default"],
      traceDeps: [
        "pg",
        "better-sqlite3",
        "pdfkit",
        "@google-cloud/translate",
        "@googleapis/sheets",
      ],
      hooks: {
        // The PDF export jobs read font files relative to the process
        // working directory at runtime, so ship them alongside the output.
        compiled: (nitro) =>
          cpSync(
            join(rootDir, "src", "assets", "fonts"),
            join(nitro.options.output.serverDir, "fonts"),
            { recursive: true },
          ),
      },
    }),
  ],
});
