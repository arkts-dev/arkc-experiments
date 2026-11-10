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
 * Build-hook asset collection.
 *
 * A package declares its prebuilt native libraries in `<package_root>/hook/build.yml`,
 * as a platform -> architecture tree of `{id, path}` entries. The `arkts` toolchain
 * runs those declarations through ninja and writes one `output.json` per
 * (package, os, arch); `arkts tool hooks` prints their absolute paths to stdout,
 * one per line. This module turns that contract into files in the destination
 * directory the platform's package format expects.
 *
 * The toolchain *prepares* those outputs as part of any `arkts build`; consuming
 * them is what places the native code. Packages without a `hook/build.yml` yield
 * an empty asset list, so no package needs to opt out. A declared asset whose
 * file has not been built is warned about and skipped — building a platform whose
 * natives were never cross-built is normal, and the toolchain leaves enforcement
 * to the consumer. A caller that cannot tolerate a missing asset (the iOS app
 * build, whose bundle must satisfy the runtime loader) opts into `failOnMissing`
 * and gets an error naming the package and the command that builds it.
 *
 * Placement is manifest-tracked rather than a directory wipe: the destinations
 * (`platforms/<os>/build/...`, an app's `entry/libs/`, a Gradle generated source
 * set) also receive artifacts from mechanisms that have not migrated to hooks
 * yet, and those must survive.
 */

import * as fs from "fs";
import * as path from "path";
import { Message } from "./message";
import { runCommandCapture } from "./spawn";

/** Manifest of what a previous collection placed, next to the assets themselves. */
const MANIFEST_NAME = ".arkui3-hook-assets.json";
const MANIFEST_VERSION = 1;

/** One `code_assets/code` entry of a hook output. */
interface HookOutputAsset {
  encoding: { file: string; id: string };
  type: string;
}

/** The hook output for one (package, os, arch), as written by the toolchain. */
interface HookOutput {
  assets: HookOutputAsset[];
  dependencies?: string[];
  status?: string;
}

/** A hook output asset plus the package it was declared by. */
interface DeclaredAsset {
  asset: HookOutputAsset;
  /** Owning package, from the output path (`<hooks>/<package>/<os>/<arch>/output.json`). */
  packageName: string;
}

interface Manifest {
  version: number;
  /** Basenames the previous collection placed in the destination directory. */
  files: string[];
}

export interface CollectHookAssetsOptions {
  /** Project root. Also the working directory of the hook invocation. */
  projectDir: string;
  /**
   * Argv prefix that runs the toolchain CLI, e.g. `["node", "<sdk>/bin/arkts.js"]`.
   * Callers supply it rather than a bare path because the SDK ships both a node
   * module and a bash proxy for the same CLI, and not every layout guarantees an
   * executable bit.
   */
  arktsCommand: string[];
  /** Hook target platform, in the toolchain's vocabulary (linux, ohos, android, darwin-macos, ...). */
  os: string;
  /** Hook target architecture, in node's vocabulary (x64, arm64, ...). */
  arch: string;
  /**
   * Build tags selecting variant assets (e.g. `["rosen"]` for graphics' ROSEN
   * backend, `["headless"]` for its headless module). Empty or absent collects
   * the untagged defaults.
   */
  tags?: string[];
  /** Directory the assets are copied into. Created when absent. */
  destDir: string;
  env?: NodeJS.ProcessEnv;
  /**
   * Throw when a declared asset's file is missing instead of warning and
   * skipping it. Callers whose artifact must satisfy a runtime loader — the iOS
   * app build — enable it so the failure names the package and the command that
   * builds its natives, rather than surfacing later as a dlopen failure.
   * Default `false`, keeping the warn-and-skip behavior everywhere else.
   */
  failOnMissing?: boolean;
}

/**
 * Run the build hooks for one target and copy every declared native library into
 * `destDir`. Returns the absolute paths placed, in hook-output order.
 *
 * @throws When the hook invocation fails, an output.json cannot be read or parsed,
 *   or two packages declare the same destination filename.
 */
export async function collectHookAssets(options: CollectHookAssetsOptions): Promise<string[]> {
  return placeAssets(options, await runHooks(options));
}

/** Invoke `arkts tool hooks` and read back the asset lists it reports. */
async function runHooks(options: CollectHookAssetsOptions): Promise<DeclaredAsset[]> {
  const [command, ...commandArgs] = options.arktsCommand;
  const stdout = await runCommandCapture(
    command,
    [
      ...commandArgs, "tool", "hooks",
      "-p", options.projectDir,
      "--platform", options.os,
      "--arch", options.arch,
      ...(options.tags ?? []).flatMap((tag) => ["--tag", tag]),
    ],
    { cwd: options.projectDir, env: options.env },
  );

  const outputPaths = stdout
    .split("\n")
    .map((line) => line.trim())
    .filter((line) => line.length > 0);

  const assets: DeclaredAsset[] = [];
  for (const outputPath of outputPaths) {
    const packageName = packageOfOutput(outputPath);
    for (const asset of readHookOutput(outputPath)) {
      assets.push({ asset, packageName });
    }
  }
  return assets;
}

/**
 * The package owning one hook output. Outputs live in
 * `.arkts_tool/hooks[-<tags>]/<package>/<os>/<arch>/output.json`, so the package
 * is the directory three levels above the file.
 */
function packageOfOutput(outputPath: string): string {
  return path.basename(path.dirname(path.dirname(path.dirname(outputPath))));
}

/**
 * The command that builds a package's iOS natives. Package names are dotted
 * (`arktsx.haptics`) while directories are not, so the package path is the name
 * with dots turned into slashes; it is looked up under each ancestor of the
 * project because a repo checkout keeps packages beside, not inside, the app.
 * When the package directory is not found (an SDK-distributed app, say), the
 * package name and script are still named, without a path that would be wrong.
 */
function nativeBuildHint(projectDir: string, packageName: string): string {
  const packageDir = packageName.replace(/\./g, "/");
  let root = projectDir;
  for (;;) {
    if (fs.existsSync(path.join(root, packageDir, "package.json"))) {
      return `build it first, e.g. npm run compile:native:darwin-ios -C ${packageDir}`;
    }
    const parent = path.dirname(root);
    if (parent === root) break;
    root = parent;
  }
  return `build it first: npm run compile:native:darwin-ios in the "${packageName}" package`;
}

/** Read one output.json and validate the asset list it carries. */
function readHookOutput(outputPath: string): HookOutputAsset[] {
  let output: HookOutput;
  try {
    output = JSON.parse(fs.readFileSync(outputPath, "utf-8")) as HookOutput;
  } catch (e: unknown) {
    const reason = e instanceof Error ? e.message : String(e);
    throw new Error(`hook output "${outputPath}" is unreadable: ${reason}`);
  }
  if (!Array.isArray(output.assets)) {
    throw new Error(`hook output "${outputPath}" carries no asset list`);
  }
  return output.assets;
}

/**
 * Prune what is no longer declared, copy what is, then record — the manifest is
 * written last, so a failure part-way leaves the previous one describing the
 * directory's actual contents.
 */
function placeAssets(options: CollectHookAssetsOptions, assets: DeclaredAsset[]): string[] {
  const byName = new Map<string, DeclaredAsset>();
  for (const declared of assets) {
    const name = path.basename(declared.asset.encoding.file);
    const previous = byName.get(name);
    if (previous !== undefined && previous.asset.encoding.file !== declared.asset.encoding.file) {
      throw new Error(
        `hook assets "${previous.asset.encoding.id}" and "${declared.asset.encoding.id}" both provide "${name}"; ` +
          `the destination directory "${options.destDir}" cannot hold both`,
      );
    }
    byName.set(name, declared);
  }

  fs.mkdirSync(options.destDir, { recursive: true });

  const manifestPath = path.join(options.destDir, MANIFEST_NAME);
  const previousFiles = readManifest(manifestPath);
  for (const staleName of previousFiles) {
    if (!byName.has(staleName)) {
      fs.rmSync(path.join(options.destDir, staleName), { force: true });
    }
  }

  const placed: string[] = [];
  for (const [name, declared] of byName) {
    const source = declared.asset.encoding.file;
    // The toolchain declares a package's assets unconditionally and only checks
    // that they exist when something consumes them (`arkts run`); a build of a
    // platform whose natives were not cross-built is a normal state, not an
    // error. Unless the caller opted into failing fast, warn rather than fail,
    // so a silent runtime dlopen failure at least has a build-time trace.
    if (!fs.existsSync(source)) {
      if (options.failOnMissing) {
        throw new Error(
          `hook asset "${name}" declared by "${declared.packageName}" has not been built: ${source}\n` +
            `  ${nativeBuildHint(options.projectDir, declared.packageName)}`,
        );
      }
      Message.warning(`  ${name} not built: ${source}`);
      continue;
    }
    const destination = path.join(options.destDir, name);
    fs.copyFileSync(source, destination);
    Message.info(`  ${name} -> ${relativeToProject(options.projectDir, destination)}`);
    placed.push(destination);
  }

  writeManifest(manifestPath, [...byName.keys()]);
  return placed;
}

/** The basenames a previous collection claimed; empty when it never ran. */
function readManifest(manifestPath: string): string[] {
  let raw: string;
  try {
    raw = fs.readFileSync(manifestPath, "utf-8");
  } catch {
    return [];
  }
  try {
    const manifest = JSON.parse(raw) as Manifest;
    if (!Array.isArray(manifest.files)) return [];
    // A format this build does not know could mean anything by `files`; pruning on
    // a guess would delete libraries, so leave the directory alone instead.
    if (manifest.version !== MANIFEST_VERSION) {
      Message.warning(
        `${path.basename(manifestPath)} has version ${manifest.version}, expected ${MANIFEST_VERSION}; nothing will be pruned`,
      );
      return [];
    }
    return manifest.files;
  } catch (e: unknown) {
    const reason = e instanceof Error ? e.message : String(e);
    Message.warning(`${path.basename(manifestPath)} is unreadable (${reason}); nothing will be pruned`);
    return [];
  }
}

/**
 * Record the declared basenames, so a later run prunes the files whose declaration
 * is gone (entry dropped, package left the graph) instead of accumulating them.
 * Declared-but-unbuilt assets are listed too: they are still part of what this
 * destination is supposed to contain, so forgetting them would defeat the prune.
 */
function writeManifest(manifestPath: string, files: string[]): void {
  const manifest: Manifest = { version: MANIFEST_VERSION, files: files.sort() };
  fs.writeFileSync(manifestPath, JSON.stringify(manifest, undefined, 2) + "\n");
}

function relativeToProject(projectDir: string, target: string): string {
  const relative = path.relative(projectDir, target);
  return relative.startsWith("..") ? target : relative;
}
