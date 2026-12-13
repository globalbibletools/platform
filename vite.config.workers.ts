import { cpSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig } from "vite";
import tsconfigPaths from "vite-tsconfig-paths";
import { nitro } from "nitro/vite";
import type { Nitro } from "nitro/types";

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

const workerPresets: Record<WorkerName, string> = {
  light: "aws-lambda",
  heavy: "node-server",
};

// Third-party packages that must stay external (traced into a pruned
// node_modules next to the built entry) rather than bundled:
// - pg is circular CommonJS internally (pg <-> pg-pool), which breaks
//   rollup's per-package chunk splitting, and its optional pg-native require
//   only works when it stays a real package on disk.
// - better-sqlite3 ships native code (nitro force-externalizes it already).
// - pdfkit resolves its standard fonts and ICC profile at runtime via
//   `createRequire(import.meta.url)` and `__dirname`-relative reads, which
//   only work from the real package directory.
// - @google-cloud/translate and @googleapis/sheets rely on dynamic requires
//   inside google-gax/protobufjs that bundlers and static analysis cannot
//   fully follow.
const traceDeps = [
  "pg",
  "better-sqlite3",
  "pdfkit",
  "@google-cloud/translate",
  "@googleapis/sheets",
];

const worker = process.env.WORKER as WorkerName | undefined;

if (worker !== "light" && worker !== "heavy") {
  throw new Error(
    "Set WORKER=light or WORKER=heavy to select which job worker to build.",
  );
}

// The PDF export jobs read font files relative to the process working
// directory at runtime (see resolveRequiredFontFile in
// InterlinearPdfGenerator), so ship them alongside the built server output.
function copyFonts(nitro: Nitro): void {
  cpSync(
    join(rootDir, "src", "assets", "fonts"),
    join(nitro.options.output.serverDir, "fonts"),
    { recursive: true },
  );
}

export default defineConfig({
  plugins: [
    tsconfigPaths({ projectDiscovery: "lazy" }),
    nitro({
      entry: workerEntryPoints[worker],
      preset: workerPresets[worker],
      output: {
        dir: join(
          rootDir,
          ".output",
          worker === "light" ? "job-worker-light" : "job-worker-heavy",
        ),
      },
      // Workers never render HTML.
      renderer: false,
      // A worker has a single entry point, so skip code splitting entirely.
      inlineDynamicImports: true,
      // nitro's default export conditions omit import/require/default, which
      // prevents nf3 from resolving packages that only expose an `exports`
      // map (pdfkit, @google-cloud/translate) and silently falls back to
      // bundling them. Add the standard conditions so traceDeps works.
      exportConditions: ["import", "require", "default"],
      traceDeps,
      hooks: {
        compiled: copyFonts,
      },
    }),
  ],
});
