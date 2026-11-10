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

import * as fs from "fs";
import * as path from "path";
import * as os from "os";
import { Runner, RunnerRunOptions, RunnerLogOptions, RunnerDownloadOptions } from "./runner";
import { AppConfig } from "../config";
import { runCommand } from "../utils/spawn";
import { Message } from "../utils/message";
import { validateAsset } from "../utils/validate-asset";
import { ZipEntry, writeZipFile } from "../utils/zip";
import { collectHookAssets } from "../utils/hook-assets";

const OH_DIST = path.join(__dirname, "..", "..", "..", "..", "arktsx/tools/ohos/dist");
const OH_TOOL = path.join(OH_DIST, "oh-tool.mjs");
const OH_CONF = path.join(OH_DIST, "..", ".ohconf.json");

const OH_UNI_PACKAGE = "oh-uni-package.json";

/** Read and parse .ohconf.json, or undefined if missing/unreadable. */
function loadOhConf(): Record<string, unknown> | undefined {
  if (!fs.existsSync(OH_CONF)) return undefined;
  try {
    return JSON.parse(fs.readFileSync(OH_CONF, "utf8"));
  } catch {
    return undefined;
  }
}

/** Resolve the configured destination directory for sdk/tools from .ohconf.json. */
function resolveDest(resource: string): string | undefined {
  const keyByResource: Record<string, string> = {
    sdk: "sdk_path",
    tools: "tools_path",
  };
  const conf = loadOhConf();
  const key = keyByResource[resource];
  if (!conf || typeof conf[key] !== "string") return undefined;
  let value = conf[key] as string;
  if (value === "~" || value.startsWith("~/")) {
    value = path.join(os.homedir(), value.slice(1));
  }
  return path.resolve(path.dirname(OH_CONF), value);
}

/** Resolve the configured version for sdk/tools from .ohconf.json. */
function resolveVersion(resource: string): string | undefined {
  const keyByResource: Record<string, string> = {
    sdk: "sdk_version",
    tools: "tools_version",
  };
  const conf = loadOhConf();
  const key = keyByResource[resource];
  if (!conf || typeof conf[key] !== "string") return undefined;
  return conf[key] as string;
}

/** Read the installed SDK version by locating oh-uni-package.json under the SDK root. */
function installedSdkVersion(sdkDest: string): string | undefined {
  if (!fs.existsSync(sdkDest)) return undefined;
  const candidates = [path.join(sdkDest, "openharmony", "ets", OH_UNI_PACKAGE)];
  // version-dir layout: <sdkDest>/<dir>/ets/oh-uni-package.json
  for (const name of fs.readdirSync(sdkDest)) {
    candidates.push(path.join(sdkDest, name, "ets", OH_UNI_PACKAGE));
  }
  for (const c of candidates) {
    if (fs.existsSync(c)) {
      try {
        const data = JSON.parse(fs.readFileSync(c, "utf8"));
        if (typeof data.version === "string") return data.version;
      } catch { /* ignore */ }
    }
  }
  return undefined;
}

/** Read the installed command-line tools version from ohpm/package.json under the tools destination. */
function installedToolsVersion(toolsDest: string): string | undefined {
  const pkg = path.join(toolsDest, "ohpm", "package.json");
  if (!fs.existsSync(pkg)) return undefined;
  try {
    const data = JSON.parse(fs.readFileSync(pkg, "utf8"));
    return typeof data.version === "string" ? data.version : undefined;
  } catch {
    return undefined;
  }
}

/** Collect files under dir as zip entries named relative to the assets root. */
function collectAssetFiles(dir: string, prefix: string, out: ZipEntry[]): void {
  for (const name of fs.readdirSync(dir).sort()) {
    const full = path.join(dir, name);
    const relative = prefix ? `${prefix}/${name}` : name;
    if (fs.lstatSync(full).isSymbolicLink()) {
      Message.warning(`  asset symlink followed, its target is packed: ${relative}`);
    }
    const stat = fs.statSync(full);
    if (stat.isDirectory()) {
      collectAssetFiles(full, relative, out);
    } else {
      out.push({ name: relative, data: fs.readFileSync(full), mtimeMs: stat.mtimeMs });
    }
  }
}

export class OhosRunner extends Runner {
  // Stable artifact location via `arkts build -o` — .arkts_tool/ is internal
  // toolchain cache and may change between toolchain versions.
  readonly abcOut = path.join(this.projectDir, "build", "ohos", this.config.name + ".abc");

  constructor(config: AppConfig, projectDir: string) {
    super(config, projectDir);
  }

  /**
   * Ensure the OpenHarmony SDK and command-line tools are available with versions
   * matching .ohconf.json. Falls back to OHOS_SDK_HOME/OHOS_TOOLS_HOME env vars
   * when the configured install is missing or mismatched.
   */
  private ensureSdkAndTools(): void {
    const sdkDest = resolveDest("sdk");
    const toolsDest = resolveDest("tools");
    const sdkOk = !!sdkDest
      && fs.existsSync(sdkDest)
      && installedSdkVersion(sdkDest) === resolveVersion("sdk");
    const toolsOk = !!toolsDest
      && fs.existsSync(toolsDest)
      && installedToolsVersion(toolsDest) === resolveVersion("tools");
    if (sdkOk && toolsOk) return;

    const envOk = !!process.env["OHOS_SDK_HOME"] && !!process.env["OHOS_TOOLS_HOME"];
    if (envOk) return;

    const sdkLabel = `OpenHarmony SDK ${resolveVersion("sdk") ?? "<unknown version>"}`;
    const toolsLabel = `OpenHarmony command-line tools ${resolveVersion("tools") ?? "<unknown version>"}`;
    let problem: string;
    if (!sdkOk && !toolsOk) {
      problem = `Missing ${sdkLabel} and ${toolsLabel}`;
    } else if (!sdkOk) {
      problem = `Missing ${sdkLabel}`;
    } else {
      problem = `Missing ${toolsLabel}`;
    }
    Message.error(problem);    
    Message.blank();
    let downloadLabel: string;
    if (!sdkOk && !toolsOk) {
      downloadLabel = "Download SDK and tools:";
    } else if (!sdkOk) {
      downloadLabel = "Download SDK:";
    } else {
      downloadLabel = "Download tools:";
    }
    Message.info(downloadLabel);
    if (!sdkOk) console.log("    arkui3 download sdk -p ohos");
    if (!toolsOk) console.log("    arkui3 download tools -p ohos");
    Message.blank();
    Message.info("Or set the environment variables:");
    if (!process.env["OHOS_SDK_HOME"]) console.log("    export OHOS_SDK_HOME=<path to OpenHarmony SDK>");
    if (!process.env["OHOS_TOOLS_HOME"]) console.log("    export OHOS_TOOLS_HOME=<path to OpenHarmony command-line tools>");
    process.exit(1);
  }

  get name(): string {
    return "ohos";
  }

  private get appDir(): string {
    return path.join(this.projectDir, "platforms", "ohos");
  }

  // HAP modules live under platforms/ohos/entry; a HAR module *is*
  // platforms/ohos (rawfile at src/main/resources/rawfile, no entry/).
  private moduleRoot(target?: string): string {
    return target === "har" ? this.appDir : path.join(this.appDir, "entry");
  }

  private bundleAppAbc(target?: string): void {
    const appRawfileDir = path.join(this.moduleRoot(target), "src", "main", "resources", "rawfile");
    if (!fs.existsSync(this.abcOut)) {
      throw new Error(`App .abc not found at ${this.abcOut}. Run 'arkui3 compile' first.`);
    }
    const destPath = path.join(appRawfileDir, `${this.config.name}.abc`);
    fs.mkdirSync(appRawfileDir, { recursive: true });
    fs.copyFileSync(this.abcOut, destPath);
  }

  /**
   * Bundle the declared arkts.yml `assets` entries into the launcher rawfile
   * as assets.zip. Entry names keep their path relative to assets/ at the zip
   * top level, so runtime extraction lands at filesDir/assets/<entry>/... —
   * matching ARKUI3_ASSETS_DIR and the DataLoader asset root. Entries naming
   * paths outside assets/ (absolute, "..") fail the build; followed symlinks
   * are warned about. With no declared assets, an existing assets.zip
   * (e.g. placed manually) is left untouched; declared assets that all went
   * missing remove any stale assets.zip from a previous build instead of
   * shipping it. Overlapping declarations collect the same file twice —
   * duplicates are skipped.
   */
  private bundleAppAssets(target?: string): void {
    const assetPaths = this.config.assets ?? [];
    if (assetPaths.length === 0) return;

    const assetsRoot = path.join(this.projectDir, "assets");
    const entries: ZipEntry[] = [];
    for (const assetPath of assetPaths) {
      const relative = validateAsset(assetPath);
      const src = path.join(assetsRoot, relative);
      if (!fs.existsSync(src)) {
        this.info(`  warning: asset path not found: ${relative}`);
        continue;
      }
      if (fs.lstatSync(src).isSymbolicLink()) {
        this.info(`  warning: asset entry is a symlink, its target is packed: ${relative}`);
      }
      const stat = fs.statSync(src);
      if (stat.isDirectory()) {
        collectAssetFiles(src, relative, entries);
      } else {
        entries.push({ name: relative, data: fs.readFileSync(src), mtimeMs: stat.mtimeMs });
      }
    }
    const zipPath = path.join(this.moduleRoot(target), "src", "main", "resources", "rawfile", "assets.zip");
    if (entries.length === 0) {
      if (fs.existsSync(zipPath)) {
        fs.rmSync(zipPath);
        this.info("  warning: no declared assets found, removed stale assets.zip");
      }
      return;
    }

    const seen = new Set<string>();
    const unique = entries.filter((entry) => {
      if (seen.has(entry.name)) {
        this.info(`  warning: duplicate asset entry skipped: ${entry.name}`);
        return false;
      }
      seen.add(entry.name);
      return true;
    });

    writeZipFile(zipPath, unique);
    const rawfileRel = target === "har" ? "src/main/resources/rawfile" : "entry/src/main/resources/rawfile";
    this.info(`  bundled ${unique.length} asset file(s) -> ${rawfileRel}/assets.zip`);
  }

  /**
   * AOT step 2 — OHOS bundling: move each compiled `.an` from build/aot/ into
   * entry/libs/arm64-v8a/ as `<name>.an.so`. The OHOS package manager only
   * installs `.so` bundle libs from there, and the runtime pairs each rawfile
   * `<name>.abc` with `<name>.an.so` (RawfileExtractor). Images missing after
   * compilation (failures ignored) are skipped — the .abc interpretation path
   * remains as fallback.
   */
  private bundleAot(aotDir: string, target?: string): void {
    const libsDir = path.join(this.moduleRoot(target), "libs", "arm64-v8a");
    fs.mkdirSync(libsDir, { recursive: true });
    // Drop stale images from previous --aot runs: the runtime pairs <name>.abc
    // with <name>.an.so by filename, so an outdated image would shadow the
    // interpreter path for newer bytecode.
    for (const file of fs.readdirSync(libsDir)) {
      if (file.endsWith(".an.so")) fs.rmSync(path.join(libsDir, file));
    }
    let bundled = 0;
    if (fs.existsSync(aotDir)) {
      for (const file of fs.readdirSync(aotDir)) {
        if (!file.endsWith(".an")) continue;
        fs.renameSync(path.join(aotDir, file), path.join(libsDir, `${file}.so`));
        this.info(`  bundled libs/arm64-v8a/${file}.so`);
        bundled++;
      }
    }
    if (bundled > 0) {
      this.success(`AOT complete: ${bundled} image(s) bundled`);
    } else {
      this.info("AOT produced no output (failures ignored) — keeping .abc fallback");
    }
  }

  /**
   * Native modules declared by the project's packages in `hook/build.yml` go into
   * the app module's `libs/arm64-v8a` — the directory `bundleAot` also writes, and
   * the one the hvigor build packages into the HAP. Only arm64 is built, so the
   * architecture token is fixed rather than taken from the host.
   */
  private async bundleHookAssets(target?: string, tags?: string[]): Promise<void> {
    await collectHookAssets({
      projectDir: this.projectDir,
      arktsCommand: ["node", this.ARKTS],
      os: "ohos",
      arch: "arm64",
      tags,
      destDir: path.join(this.moduleRoot(target), "libs", "arm64-v8a"),
      env: this.sdkEnv,
    });
  }

  async compile(options: RunnerRunOptions): Promise<void> {
    this.info("Compiling .ets → .abc ...");
    await runCommand("node", [
      this.ARKTS, "build", "--platform", "ohos", "-o", this.abcOut,
      ...(options.mode === "release" ? ["--release"] : []),
    ], {
      cwd: this.projectDir,
      env: this.sdkEnv
    });
    this.info("Compilation complete");
  }

  async build(options: RunnerRunOptions): Promise<void> {
    this.ensureSdkAndTools();
    this.info("Building", this.config.name, "for OpenHarmony...");
    if (options.headless) {
      this.info("Headless mode enabled");
    }
    if (options.target) {
      this.info("Build target:", options.target);
    }
    this.info("Platform dir:", path.join(this.projectDir, "platforms", "ohos"));

    this.bundleAppAbc(options.target);
    this.bundleAppAssets(options.target);
    await this.bundleHookAssets(options.target, options.tags);

    if (options.aot) {
      const aotDir = await this.aotCompile(this.abcOut, "arm64");
      this.bundleAot(aotDir, options.target);
    }

    // A HAR is assembled from its app shell (har-builder/), which supplies the
    // AppScope + appTasks root; the module itself (platforms/ohos) is a harTasks
    // leaf with no AppScope/app.json5, which oh-tool rejects as an invalid root.
    const buildRoot = options.target === "har"
        ? path.join(this.appDir, "har-builder")
        : this.appDir;
    const buildArgs = [OH_TOOL, "build", "-p", buildRoot];
    if (options.target) buildArgs.push("-t", options.target);
    await runCommand("node", buildArgs, {
      cwd: buildRoot,
      env: { ...process.env, ...this.sdkEnv },
    });

    this.success("Build complete");
  }

  async install(options: RunnerRunOptions): Promise<void> {
    this.ensureSdkAndTools();
    this.info("Installing...");
    await runCommand("node", [OH_TOOL, "run", "-i", "-p", this.appDir], { cwd: this.appDir });
    this.success("Install complete");
  }

  async uninstall(options: RunnerRunOptions): Promise<void> {
    this.ensureSdkAndTools();
    this.info("Uninstalling...");
    await runCommand("node", [OH_TOOL, "run", "-u", "-p", this.appDir], { cwd: this.appDir });
    this.success("Uninstall complete");
  }

  async launch(options: RunnerRunOptions): Promise<void> {
    this.ensureSdkAndTools();
    this.info("Launching...");
    try {
      await runCommand("node", [OH_TOOL, "run", "-r", "-p", this.appDir], { cwd: this.appDir });
    } catch {
      Message.error("[ohos] App not installed on device. Run 'arkui3 run -p ohos -i' first.");
      process.exit(1);
    }
    this.success("Launched");
  }

  async devices(options: RunnerRunOptions): Promise<void> {
    await runCommand("node", [OH_TOOL, "run", "-l", "-p", this.appDir], { cwd: this.appDir });
  }

  async log(options: RunnerLogOptions): Promise<void> {
    this.ensureSdkAndTools();

    if (options.clear) {
      this.info("Clearing hilog buffer...");
      await runCommand("node", [OH_TOOL, "log", "-p", this.appDir, "--clear"], { cwd: this.appDir });
      return;
    }

    this.info("Streaming hilog for", this.config.name, "(Ctrl+C to stop)...");
    const logArgs = ["log", "-p", this.appDir];
    if (options.filter) {
      this.info("Tag filter:", options.filter);
      logArgs.push("--tag", options.filter);
    }
    await runCommand("node", [OH_TOOL, ...logArgs], { cwd: this.appDir });
  }

  async download(resource: string, options?: RunnerDownloadOptions): Promise<void> {
    const resources = resource ? [resource] : ["sdk", "tools"];
    for (const res of resources) {
      if (res !== "sdk" && res !== "tools") {
        Message.error(`[ohos] Unknown resource "${res}". Expected: sdk, tools`);
        process.exit(1);
      }

      const dest = resolveDest(res);
      this.info(`Downloading OpenHarmony ${res.toUpperCase()} to ${dest}...`);
      await runCommand("node", [OH_TOOL, "download", "-a", res], { cwd: this.projectDir });
      this.success(`${res.toUpperCase()} download complete`);
    }
  }
}
