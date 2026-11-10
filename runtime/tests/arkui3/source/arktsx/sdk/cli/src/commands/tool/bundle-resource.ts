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
import * as path from "path";
import { Message } from "../../utils/message";
import { bundlePlatformResources } from "../../utils/platform-bundle";

/**
 * Registers `arkui3 tool bundle-resource <project_dir> <out_dir> --platform <p>`.
 *
 * Bundles ArkTS resources into a platform application package by:
 *
 *   1. generating resources.ets (and resources-manifest.txt) via resource-plugin,
 *   2. spawning `arkts build --platform <p> --output <out_dir>/assets/abc/arkui3.abc`,
 *   3. copying declared assets into <out_dir>/assets/resources/,
 *   4. collecting the package hooks' native libraries into the platform's
 *      native directory.
 *
 * with `cwd = <project_dir>`. Only `android` and `linux` are supported for now.
 *
 * This command is the entry point invoked by the SDK's
 * `bin/android-bundle-resources` proxy scripts, which the
 * `arkts.android.app` Gradle plugin calls with two positional arguments
 * (project root, output directory). The proxy scripts resolve and dispatch
 * to `dist/arkui3.js`; this leaf does the actual work.
 *
 * Failure propagation: a non-zero exit from `arkts build` rejects through
 * `runCommand` and terminates the process with code 1 (Node default for
 * unhandled rejection), which the Gradle plugin observes as a build failure.
 */
export function registerBundleResource(parent: Command): void {
  parent
    .command("bundle-resource")
    .description("Bundle ArkTS resources into a platform application package")
    .option("-p, --platform <platform>", "Target platform (android|linux)", "android")
    .argument("<project_dir>", "Path to the ArkTS project")
    .argument("<out_dir>", "Output directory for bundled resources")
    .action(async (projectDir: string, outDir: string, options: { platform: string }) => {
      const platform = options.platform ?? "android";
      try {
        await bundlePlatformResources({
          projectDir: path.resolve(projectDir),
          outDir: path.resolve(outDir),
          platform,
        });
      } catch (e: unknown) {
        const reason = e instanceof Error ? e.message : String(e);
        Message.error(`bundle-resource: ${reason}`);
        process.exit(1);
      }

      Message.success(`Bundled ${platform} resources into ${outDir}`);
    });
}
