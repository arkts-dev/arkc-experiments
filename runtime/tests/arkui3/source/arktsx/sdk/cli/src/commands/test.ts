/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { Command } from "commander";
import * as fs from "fs";
import * as path from "path";
import { collectTags } from "../runners/runner";
import { resolveSdkRoot } from "../utils/sdkRoot";
import { runCommand } from "../utils/spawn";
import { Message } from "../utils/message";

/** The `arkts` CLI bundled with this SDK — resolved once for all test runs. */
function arktsCli(): string {
  let sdkRoot: string;
  try {
    sdkRoot = resolveSdkRoot();
  } catch (e) {
    Message.error(`Cannot locate the ArkUI3 SDK: ${e instanceof Error ? e.message : String(e)}`);
    process.exit(1);
  }
  const arkts = path.join(sdkRoot, "bin", "arkts.js");
  if (!fs.existsSync(arkts)) {
    Message.error(`arkts CLI not found at ${arkts} — is the SDK installation complete?`);
    process.exit(1);
  }
  return arkts;
}

/**
 * `arkui3 test` — thin wrapper over `arkts test`.
 *
 * `--tag headless` pins this command's contract (tests build against the
 * headless native assets), and KOALA_DLOPEN_ENABLED=1 preserves the opt-in the
 * old SDK test runner exported for the Libc.dlopen family.
 */
export function registerTest(program: Command): void {
  program
    .command("test")
    .description("Compile and run tests for the current project via `arkts test` (headless)")
    .option("-p, --project <path>", "Project root (default: cwd)")
    .option("--no-build", "Skip the build step; run the existing test artifact")
    .option("--tag <name>", "Additional build tag selecting hook/build.yml assets (repeatable)", collectTags, [])
    // Long-only: the program owns `-v, --version`, so a `-v` alias here would
    // be swallowed by it and print the version instead of running tests.
    .option("--verbose", "Build verbosely and print the ark invocation")
    .action(
      async (options: {
        project?: string;
        build?: boolean;
        tag?: string[];
        verbose?: boolean;
      }) => {
        const project = path.resolve(options.project ?? process.cwd());
        if (!fs.existsSync(project)) {
          Message.error(`Project directory does not exist: ${project}`);
          process.exit(1);
        }

        const arkts = arktsCli();
        const tags = [...new Set(["headless", ...(options.tag ?? [])])].sort();
        const args = [arkts, "test", "-p", project];
        if (options.build === false) args.push("--no-build");
        for (const tag of tags) args.push("--tag", tag);
        if (options.verbose) args.push("--verbose");

        try {
          await runCommand("node", args, {
            cwd: project,
            env: { ...process.env, KOALA_DLOPEN_ENABLED: "1" },
          });
        } catch {
          // arkts already printed the failing suites to stderr.
          Message.error("Tests failed. See the output above for details.");
          process.exit(1);
        }
      },
    );
}
