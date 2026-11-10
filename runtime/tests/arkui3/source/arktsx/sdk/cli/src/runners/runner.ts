import { AppConfig } from "../config";
import * as crypto from "crypto";
import * as path from "path";
import * as fs from "fs";
import { resolveSdkRoot, resolvePandaSdk } from "../utils/sdkRoot";
import { generateArktsResources } from "../utils/resource-plugin";
import { runCommand } from "../utils/spawn";
import { Message } from "../utils/message";
import { ARK_AOT_FLAGS, ARK_AOT_CLI_TIMEOUT_MS } from "../utils/ark-aot";

export type BuildMode = "debug" | "release";

export interface RunnerRunOptions {
  headless?: boolean;
  launch?: boolean;
  executable?: string;
  /** Build artifact target (e.g. hap/app on ohos, apk/aab on android). */
  target?: string;
  /** Launch on iOS Simulator instead of a physical device. */
  simulator?: boolean;
  /** Build mode: "debug" (default) keeps @Debug-annotated code, "release" erases it. */
  mode?: BuildMode;
  /** AOT-compile the app bytecode; bundling into the artifact is per-platform. */
  aot?: boolean;
  /** Target architecture for the bundle (linux: x64|arm64; default: the host). */
  arch?: string;
  /**
   * Build tags selecting variant native assets from package hooks — e.g.
   * `["rosen"]` for an OHOS ROSEN graphics build. Empty selects the defaults.
   */
  tags?: string[];
}

/** Commander collector for repeatable --tag options. */
export function collectTags(value: string, previous: string[]): string[] {
  return [...previous, value];
}

export interface RunnerLogOptions {
  follow?: boolean;
  clear?: boolean;
  filter?: string;
}

export interface RunnerDownloadOptions {
  /** SDK version or channel, if applicable. */
  version?: string;
  /** Custom SDK root path (overrides env vars and default). */
  sdkRoot?: string;
}

export abstract class Runner {
  constructor(
    protected config: AppConfig,
    protected projectDir: string,
  ) {}

  abstract get name(): string;

  async run(options: RunnerRunOptions): Promise<void> {
    if (!options.launch) {
      await this.generateResources();
      await this.compile(options);
      await this.build(options);
    }
    await this.launch(options);
  }

  /** Generate resources.ets (compile-time resource accessors) via resource-plugin. */
  async generateResources(): Promise<void> {
    await generateArktsResources(this.projectDir);
  }

  /** Compile ArkTS → .abc and link. */
  async compile(options: RunnerRunOptions): Promise<void> {}

  /** Platform-specific build (.apk, .hap, .ipa). */
  async build(options: RunnerRunOptions): Promise<void> {}

  /** Install on a device / emulator (no launch). No-op on desktop platforms. */
  async install(options: RunnerRunOptions): Promise<void> {}

  /** Uninstall from a device / emulator. */
  async uninstall(options: RunnerRunOptions): Promise<void> {
    Message.error(`[${this.name}] uninstall command not implemented for this platform`);
    process.exit(1);
  }

  /** Install and launch on a device / emulator. */
  async launch(options: RunnerRunOptions): Promise<void> {}

  /** List connected devices. */
  async devices(options: RunnerRunOptions): Promise<void> {}

  /** Stream logs from the running application. */
  async log(options: RunnerLogOptions): Promise<void> {
    Message.error(`[${this.name}] log command not implemented for this platform`);
    process.exit(1);
  }

  /** Download platform dependencies (SDK, NDK, toolchains, etc.). */
  async download(resource: string, options?: RunnerDownloadOptions): Promise<void> {
    Message.error(`[${this.name}] download command not implemented for this platform`);
    process.exit(1);
  }

  protected info(...args: unknown[]): void {
    Message.info(`[${this.name}] ` + args.join(" "));
  }
  
  protected success(...args: unknown[]): void {
    Message.success(`[${this.name}] ` + args.join(" "));
  }

  /** SDK root directory (ARKUI3_SDK_ROOT). */
  SDK_ROOT = resolveSdkRoot();

  /** Path to the `arkts` CLI tool. */
  get ARKTS(): string {
    return path.join(this.SDK_ROOT, "bin", "arkts.js");
  }

  get PACKAGES_DIR(): string {
    const candidates = [
      path.join(this.SDK_ROOT, "packages", ".packages"),
      path.join(this.SDK_ROOT, "arktsx", ".packages"),
    ];
    for (const dir of candidates) {
      if (fs.existsSync(dir)) return dir;
    }
    return candidates[0];
  }

  /** CLI entry for self-invocation — mirrors the candidate order of bin/arkui3. */
  protected get cliEntry(): string {
    const candidates = [
      path.join(this.SDK_ROOT, "arktsx", "sdk", "cli"),
      path.join(this.SDK_ROOT, "cli"),
    ];
    for (const candidate of candidates) {
      if (fs.existsSync(candidate)) return candidate;
    }
    throw new Error(`arkui3 CLI not found under ${this.SDK_ROOT}`);
  }

  /** Neutral scratch dir where compiled .an images land before platform bundling. */
  protected get aotOutDir(): string {
    return path.join(this.projectDir, "build", "aot");
  }

  /**
   * AOT step 1 — compilation (platform-agnostic): `arkui3 tool aot` compiles
   * etsstdlib.abc and the given app .abc into bare `.an` images in build/aot/.
   * Bundling the images into the platform artifact is step 2, implemented per
   * platform (only OHOS so far).
   */
  protected async aotCompile(abc: string, arch?: "arm64" | "arm32"): Promise<string> {
    const aotDir = this.aotOutDir;
    // Drop stale images (e.g. from a previous platform/arch run) so platform
    // bundling never picks up images that don't belong to this build.
    fs.mkdirSync(aotDir, { recursive: true });
    for (const file of fs.readdirSync(aotDir)) {
      if (file.endsWith(".an")) fs.rmSync(path.join(aotDir, file));
    }
    await this.compileStdlibImage(aotDir, arch);
    this.info("AOT compiling", path.basename(abc), "via arkui3 tool aot ...");
    const args = [this.cliEntry, "tool", "aot", abc, "-o", aotDir];
    if (arch) args.push("--arch", arch);
    await runCommand("node", args, { timeout: ARK_AOT_CLI_TIMEOUT_MS });
    return aotDir;
  }

  /**
   * etsstdlib.abc is fixed per panda SDK version, so its AOT image — the
   * dominant compile cost — is cached under the SDK root (shared across
   * projects, survives project cleans). Cache key: panda version + a hash of
   * the ark_aot flags (utils/ark-aot.ts — changing a flag invalidates cached
   * images automatically); the arch lives in the directory name. Falls back
   * to per-run compilation when the panda version cannot be resolved or the
   * cache directory is not writable.
   */
  private async compileStdlibImage(aotDir: string, arch?: "arm64" | "arm32"): Promise<void> {
    const pandaSdk = resolvePandaSdk();
    let version: string | undefined;
    try {
      version = JSON.parse(fs.readFileSync(path.join(pandaSdk, "package.json"), "utf-8")).version;
    } catch {
      version = undefined;
    }
    const cacheDir = version === undefined
      ? undefined
      : path.join(this.SDK_ROOT, "cache", "aot", arch ?? "host");
    const flagsHash = crypto
      .createHash("sha256")
      .update(JSON.stringify([...ARK_AOT_FLAGS]))
      .digest("hex")
      .slice(0, 12);
    const stampKey = `${version ?? ""}|${flagsHash}`;

    if (cacheDir !== undefined) {
      let stamp: string | undefined;
      try {
        stamp = fs.readFileSync(path.join(cacheDir, "etsstdlib.stamp"), "utf-8");
      } catch {
        stamp = undefined;
      }
      const cachedAn = path.join(cacheDir, "etsstdlib.an");
      if (stamp === stampKey && fs.existsSync(cachedAn)) {
        fs.copyFileSync(cachedAn, path.join(aotDir, "etsstdlib.an"));
        this.info("etsstdlib.an: cache hit", cacheDir);
        return;
      }
    }

    this.info("AOT compiling etsstdlib.abc via arkui3 tool aot ...");
    const args = [
      this.cliEntry,
      "tool",
      "aot",
      path.join(pandaSdk, "ets", "etsstdlib.abc"),
      "-o",
      aotDir,
    ];
    if (arch) args.push("--arch", arch);
    await runCommand("node", args, { timeout: ARK_AOT_CLI_TIMEOUT_MS });

    if (cacheDir !== undefined) {
      const produced = path.join(aotDir, "etsstdlib.an");
      try {
        if (fs.existsSync(produced)) {
          fs.mkdirSync(cacheDir, { recursive: true });
          fs.copyFileSync(produced, path.join(cacheDir, "etsstdlib.an"));
          fs.writeFileSync(path.join(cacheDir, "etsstdlib.stamp"), stampKey);
        }
      } catch {
        // Unwritable SDK root — the cache is best-effort
      }
    }
  }

  /** Environment with ARKUI3_SDK_ROOT set. */
  get sdkEnv(): NodeJS.ProcessEnv {
    return {
      ...process.env,
      ARKUI3_SDK_ROOT: this.SDK_ROOT,
      LD_LIBRARY_PATH: this.PACKAGES_DIR,
    };
  }
}
