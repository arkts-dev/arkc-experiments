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

/**
 * Shared packaging pipeline for a platform application tree:
 *
 *   1. generate resources.ets (and resources-manifest.txt) via resource-plugin,
 *   2. compile the app .abc via `arkts build --platform <p> --output <out>/assets/abc/arkui3.abc`,
 *   3. copy declared assets into <out>/assets/resources/,
 *   4. copy the panda stdlib for linux,
 *   5. collect native libraries declared by package build hooks into the
 *      platform's native directory.
 *
 * `arkui3 tool bundle-resource` (android/gradle) and `arkui3 tool assemble`
 * (linux/cmake) both run this pipeline; the linux assemble step adds the
 * ephemeral headers and the Panda runtime staging on top.
 */

import * as fs from "fs";
import * as path from "path";
import { runCommand } from "./spawn";
import { resolveSdkRoot, resolvePandaSdk } from "./sdkRoot";
import { generateArktsResources } from "./resource-plugin";
import { Message } from "./message";
import { validateAsset } from "./validate-asset";
import { loadAppConfig } from "../config";
import { collectHookAssets } from "./hook-assets";

/**
 * Where each platform's hook assets belong, relative to the bundle output
 * directory, and the architecture they are collected for:
 *
 *   linux   — `lib` is the launcher's native library directory; the bundle's
 *             RUNPATH `$ORIGIN/lib` resolves a library placed there without
 *             LD_LIBRARY_PATH. The hook architecture defaults to the host and
 *             is overridden by `tool assemble --arch` (x64|arm64).
 *   macos   — `lib` is the launcher's native library directory too; the
 *             bundle's rpath `@executable_path/lib` resolves the dylibs the
 *             way `$ORIGIN/lib` does on linux. Hook platform is the
 *             toolchain's `darwin-macos` id; arch is the host (arm64).
 *   android — the arkts.android.app plugin wires this `jniLibs` into the
 *             packaged source set; only arm64 is built, so the architecture
 *             token is fixed rather than taken from the host.
 *
 * `toolchain` is the smart-arkts platform id (`platformDependencies` keys and
 * `arkts build --platform`), which differs from the CLI/directory name for
 * macos (`platforms/macos` but `darwin-macos`).
 */
export const HOOK_TARGETS = new Map<
  string,
  { os: string; toolchain: string; arch: string; destDir: string[] }
>([
  ["linux", { os: "linux", toolchain: "linux", arch: process.arch, destDir: ["lib"] }],
  ["macos", { os: "darwin-macos", toolchain: "darwin-macos", arch: process.arch, destDir: ["lib"] }],
  ["android", { os: "android", toolchain: "android", arch: "arm64", destDir: ["jniLibs", "arm64-v8a"] }],
]);

/** Toolchain platform id for a CLI platform name (throws on unknown). */
export function toolchainPlatformId(platform: string): string {
  const entry = HOOK_TARGETS.get(platform);
  if (entry === undefined) {
    throw new Error(
      `platform "${platform}" is not supported yet (only ${[...HOOK_TARGETS.keys()].join(", ")})`,
    );
  }
  return entry.toolchain;
}

export interface PlatformBundleOptions {
  /** ArkTS project root; also the working directory of the compiler. */
  projectDir: string;
  /** Output directory that receives `assets/` and the hook destination. */
  outDir: string;
  /** One of the HOOK_TARGETS platforms (android|linux|macos). */
  platform: string;
  /**
   * Hook target architecture in node's vocabulary (x64|arm64). Defaults to
   * the platform's [`HOOK_TARGETS`] entry (host arch for the desktop
   * platforms, fixed arm64 for android); callers such as `tool assemble`
   * override it.
   */
  arch?: string;
  /**
   * Build tags selecting variant native assets (e.g. `["headless"]` for the
   * linux MCP module, `["rosen"]` for the OHOS ROSEN backend). Empty selects
   * the untagged defaults declared in each package's hook/build.yml.
   */
  tags?: string[];
}

/**
 * Bundle the project for one platform. Throws when the platform is unknown or
 * any step of the pipeline fails; on success `<outDir>/assets` and the hook
 * destination are populated.
 */
export async function bundlePlatformResources(options: PlatformBundleOptions): Promise<void> {
  const { projectDir, outDir, platform } = options;
  const hookDestination = HOOK_TARGETS.get(platform);
  if (hookDestination === undefined) {
    throw new Error(
      `platform "${platform}" is not supported yet (only ${[...HOOK_TARGETS.keys()].join(", ")})`,
    );
  }
  const hookArch = options.arch ?? hookDestination.arch;

  const outputPath = path.join(outDir, "assets", "abc", "arkui3.abc");
  const sdkRoot = resolveSdkRoot();
  const config = loadAppConfig(projectDir);
  const assetPaths = config.assetsByPlatform?.[platform] ?? config.assets ?? [];
  // Reject entries escaping assets/ before the resource plugin walks them
  // into resources-manifest.txt (which ships inside the app package).
  for (const assetPath of assetPaths) {
    validateAsset(assetPath);
  }

  // The desktop launchers (linux, macos) enumerate boot .abc from
  // assets/abc/, so include the panda stdlib alongside the app .abc (android
  // gets it from the Gradle copyPackagesToAssets step instead).
  if (platform === "linux" || platform === "macos") {
    const etsstdlibSrc = path.join(resolvePandaSdk(), "ets", "etsstdlib.abc");
    const etsstdlibDst = path.join(outDir, "assets", "abc", "etsstdlib.abc");
    if (fs.existsSync(etsstdlibSrc)) {
      fs.mkdirSync(path.dirname(etsstdlibDst), { recursive: true });
      fs.copyFileSync(etsstdlibSrc, etsstdlibDst);
      Message.info(`  etsstdlib.abc → assets/abc/etsstdlib.abc`);
    } else {
      Message.info(`  warning: etsstdlib.abc not found at ${etsstdlibSrc}`);
    }
  }

  await generateArktsResources(
    projectDir,
    assetPaths.length > 0
      ? { out: path.join(outDir, "assets", "resources-manifest.txt"), assets: assetPaths }
      : undefined,
  );

  // Bundle declared assets (arkts.yml) into the package assets directory.
  if (assetPaths.length > 0) {
    const destRoot = path.join(outDir, "assets");
    for (const assetPath of assetPaths) {
      const src = path.join(projectDir, "assets", assetPath);
      if (!fs.existsSync(src)) {
        Message.info(`  warning: asset path not found: ${assetPath}`);
        continue;
      }

      const dest = path.join(destRoot, "resources", assetPath);
      const stat = fs.statSync(src);
      if (stat.isDirectory()) {
        fs.cpSync(src, dest, { recursive: true });
      } else {
        fs.mkdirSync(path.dirname(dest), { recursive: true });
        fs.cpSync(src, dest);
      }
      Message.info(`  assets/${assetPath} → resources/${assetPath}`);
    }
  }

  // Build mode is delivered via ARKUI3_BUILD_MODE, set by the platform runner
  // (DesktopRunner exports it into the cmake build; AndroidRunner through the
  // Gradle daemon → android-bundle-resources chain).
  const buildMode = process.env.ARKUI3_BUILD_MODE;
  const buildArgs = [
    "build",
    "--platform",
    hookDestination.toolchain,
    "--output",
    outputPath,
    ...(buildMode === "release" ? ["--release"] : []),
  ];
  await runCommand(path.join(sdkRoot, "bin", "arkts"), buildArgs, { cwd: projectDir });

  // Native modules declared by the project's packages in hook/build.yml are
  // collected as part of the bundling this pipeline already performs — it owns
  // the destination layout for these platforms. Runs after the compile, whose
  // dependency install is what writes the package config the hooks are found
  // from.
  await collectHookAssets({
    projectDir,
    arktsCommand: ["node", path.join(sdkRoot, "bin", "arkts.js")],
    os: hookDestination.os,
    arch: hookArch,
    tags: options.tags,
    destDir: path.join(outDir, ...hookDestination.destDir),
  });
}
