import { Command } from "commander";
import * as path from "path";
import * as fs from "fs";
import { execFileSync } from "child_process";
import { Message } from "../utils/message";

export function registerPack(program: Command): void {
  program
    .command("pack")
    .description("Package application as self-contained redistributable")
    .option("-p, --package <name>", "Package name to pack (default: auto-detect from cwd)")
    .option("--output <dir>", "Output directory")
    .option("--aot", "Include AOT compilation on first run")
    .option("--sfx", "Create single-file self-extracting native executable")
    .option("--encrypt-key <hex>", "AES-256-GCM 64-hex-char key for payload encryption")
    .option("--tarball", "Also produce .tar.gz archive")
    .option("--with-grasp", "Include grasp server")
    .option("--env <KEY=VAL...>", "Environment variables for launcher", collectEnv, [])
    .action(async (options) => {
      const cwd = process.cwd();
      const pkgArg = options.package || path.basename(cwd);

      // Resolve SDK root (same logic as arkui3.ts runner)
      const sdkRoot = resolveSdkRoot();

      // Locate pack.mjs — in dev layout it's at root/scripts/pack.mjs
      const packScript = path.join(sdkRoot, "scripts", "pack.mjs");
      if (!fs.existsSync(packScript)) {
        Message.error(`[pack] pack.mjs not found at ${packScript}`);
        process.exit(1);
      }

      // Build the argument list
      const args = ["--package", pkgArg];
      if (options.aot) args.push("--aot");
      if (options.sfx) args.push("--sfx");
      if (options.tarball) args.push("--tarball");
      if (options["with-grasp"]) args.push("--with-grasp");
      if (options["encrypt-key"]) args.push("--encrypt-key", options["encrypt-key"]);
      if (options.output) args.push("--output", options.output);
      for (const env of options.env) args.push("--env", env);

      console.log(`[pack] Invoking: node scripts/pack.mjs ${args.join(" ")}`);

      try {
        execFileSync("node", [packScript, ...args], {
          cwd: sdkRoot,
          stdio: "inherit",
          env: { ...process.env },
        });
      } catch (e) {
        process.exit(1);
      }
    });
}

function resolveSdkRoot(): string {
  // Walk up from the CLI to find the monorepo root (which has scripts/pack.mjs).
  // The SDK CLI is at arktsx/sdk/cli/dist/arkui3.js, so we need to go up
  // through the sdk/cli, arktsx, and root levels.
  let cur = fs.realpathSync(__dirname);
  while (true) {
    if (fs.existsSync(path.join(cur, "scripts", "pack.mjs"))) {
      return cur;
    }
    const next = path.dirname(cur);
    if (next === cur) break;
    cur = next;
  }
  Message.error("[pack] Cannot find SDK root (scripts/pack.mjs not found)");
  process.exit(1);
}

function collectEnv(val: string, memo: string[]): string[] {
  memo.push(val);
  return memo;
}
