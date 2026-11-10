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

import * as path from "path";
import * as fs from "fs";
import { Runner, RunnerRunOptions } from "./runner";
import { runCommand } from "../utils/spawn";
import { Message } from "../utils/message";
import { resolveTargetArch } from "../utils/target-arch";

/**
 * Shared build/launch flow for the cmake desktop platforms (linux, macos):
 *
 *   1. `arkui3 tool generate-plugins` resolves the package graph into
 *      platforms/<os>/arkui (generated plugin list, entry, symlinks),
 *   2. cmake configures/builds/installs onto the self-contained bundle
 *      (platforms/<os>/build/<arch>/<mode>/bundle/{<binary>,lib/,assets/}) —
 *      the `arkui3_assemble` cmake target runs `arkui3 tool assemble` while
 *      building,
 *   3. launch runs the bundled executable (no `arkts run` at runtime).
 *
 * Subclasses supply only what differs: the toolchain file for a non-host
 * architecture, the launch environment and the device listing.
 */
export abstract class DesktopRunner extends Runner {
  /** Requested bundle architecture; the host when `--arch` is absent. */
  protected targetArch(options: RunnerRunOptions): string {
    return resolveTargetArch(options.arch);
  }

  /** Resolved build mode; matches the CMake `ARKUI3_BUILD_MODE` vocabulary. */
  protected buildMode(options: RunnerRunOptions): "debug" | "release" {
    return options.mode === "release" ? "release" : "debug";
  }

  protected get cmakeDir(): string {
    return path.join(this.projectDir, "platforms", this.name);
  }

  /**
   * CMake binary dir: platforms/<os>/build/<arch>/<mode> (Flutter's
   * build/<os>/<arch>/<mode> relocated under the platform directory).
   */
  protected cmakeBuildDir(mode: string, arch: string): string {
    return path.join(this.cmakeDir, "build", arch, mode);
  }

  /** Bundle root: <binary>, lib/ (Panda runtime + native modules), assets/. */
  protected bundleDir(mode: string, arch: string): string {
    return path.join(this.cmakeBuildDir(mode, arch), "bundle");
  }

  /**
   * The executable is named after the project directory (arktsx/demo →
   * bundle/demo) — the same convention as the Android template's {{appName}}
   * (create.ts) and the platform CMakeLists' BINARY_NAME.
   */
  protected nativeBin(mode: string, arch: string): string {
    return path.join(this.bundleDir(mode, arch), path.basename(this.projectDir));
  }

  /**
   * `-DCMAKE_TOOLCHAIN_FILE` to select for a requested architecture, or
   * `undefined` for a host-native build (which loads none). Platforms with a
   * single-variant SDK override this to reject other architectures.
   */
  protected toolchainFileFor(_arch: string): string | undefined {
    return undefined;
  }

  /**
   * Reject a host that cannot produce this platform's bundle. The desktop
   * bundles are host-native: linux compiles/link with the host linux toolchain
   * and ELF natives, macos with Apple clang and Mach-O natives. Without this,
   * a wrong-host build fails deep in the linker with a foreign flag error
   * (e.g. `ld: unknown options: --no-as-needed` when the default `-p linux`
   * runs on a macOS host).
   */
  protected checkHostPlatform(): void {}

  async build(options: RunnerRunOptions): Promise<void> {
    this.checkHostPlatform();
    if (!fs.existsSync(path.join(this.cmakeDir, "CMakeLists.txt"))) {
      this.info(`No platforms/${this.name}/CMakeLists.txt found, skipping native launcher build.`);
      return;
    }

    const mode = this.buildMode(options);
    const arch = this.targetArch(options);
    const buildDir = this.cmakeBuildDir(mode, arch);
    const bundleDir = this.bundleDir(mode, arch);
    const buildType = mode === "release" ? "Release" : "Debug";

    // Variant assets (graphics' headless/rosen modules) are selected by build
    // tags. The assemble action runs inside cmake, so the tags travel in the
    // environment the cmake build inherits; `tool assemble --tag` overrides it.
    const env: NodeJS.ProcessEnv = { ...this.sdkEnv };
    if (options.tags !== undefined && options.tags.length > 0) {
      env.ARKUI3_BUILD_TAGS = options.tags.join(",");
    }

    // Resolves the package graph into generated_plugins.cmake,
    // ephemeral/generated_config.cmake and ephemeral/.plugin_symlinks before
    // cmake configures; the .abc/assets/runtime staging happens inside the
    // cmake build via `arkui3 tool assemble`.
    this.info("Generating platform plugins (generate-plugins) ...");
    await runCommand(
      "node",
      [this.cliEntry, "tool", "generate-plugins", this.projectDir, "--platform", this.name, "--arch", arch],
      { cwd: this.projectDir, env },
    );
    this.verifyGeneratedPlugins();

    // Cross builds select the compiler environment through the per-arch
    // toolchain; ARKUI3_TARGET_ARCH then comes from the toolchain (cross) or
    // from generated_config.cmake (host). Native builds load neither.
    const cmakeArgs = [
      "-S", this.cmakeDir,
      "-B", buildDir,
      `-DCMAKE_BUILD_TYPE=${buildType}`,
      `-DCMAKE_INSTALL_PREFIX=${bundleDir}`,
      `-DARKUI3_BUILD_MODE=${mode}`,
    ];
    const toolchain = this.toolchainFileFor(arch);
    if (toolchain !== undefined) {
      cmakeArgs.push(`-DCMAKE_TOOLCHAIN_FILE=${toolchain}`);
    }

    this.info("Configuring native launcher via CMake...");
    await runCommand("cmake", cmakeArgs, { env });

    this.info("Building native launcher via CMake...");
    await runCommand("cmake", ["--build", buildDir], { env });

    this.info("Installing bundle...");
    await runCommand("cmake", ["--install", buildDir], { env });

    this.success(`Native launcher built: ${this.nativeBin(mode, arch)}`);

    if (options.aot) {
      const aotDir = await this.aotCompile(path.join(bundleDir, "assets", "abc", "arkui3.abc"));
      this.info(`AOT images left in ${aotDir} — bundling into the artifact is not implemented for ${this.name}`);
    }
  }

  /**
   * Fails the build when cmake is about to read a plugin tree that is not there.
   *
   * `arkui/ephemeral/` is generated on every build and is gitignored;
   * `arkui/generated_plugins.cmake` is checked in. So a fresh clone, a clean
   * that swept ignored files, or a run where plugin generation did not happen
   * leaves the generated list naming plugins whose `add_subdirectory` sources
   * do not exist. cmake then reports the first missing path — a directory under
   * `ephemeral/.plugin_symlinks` — as a fatal error, which names neither the
   * cause nor the remedy: the path looks like a typo rather than a tree that
   * was never built.
   *
   * Reading the same list cmake reads, and resolving the same path it resolves,
   * makes the build stop with the plugin that is missing. It cannot help a CLI
   * old enough to have no `generate-plugins` step at all — that one never
   * reaches this code — but it covers every run that does reach it with a tree
   * that generation failed to produce.
   */
  private verifyGeneratedPlugins(): void {
    const arkuiDir = path.join(this.cmakeDir, "arkui");
    const generated = path.join(arkuiDir, "generated_plugins.cmake");
    if (!fs.existsSync(generated)) {
      // Nothing to cross-check: cmake reports the missing include itself.
      return;
    }
    const platformDir = path.join(arkuiDir, "ephemeral", ".plugin_symlinks");
    const missing = parsePluginList(fs.readFileSync(generated, "utf8")).filter(
      (name) => !fs.existsSync(path.join(platformDir, name, "platforms", this.name, "CMakeLists.txt")),
    );
    if (missing.length === 0) {
      return;
    }

    Message.error(`[${this.name}] generated plugin tree is incomplete: ${missing.join(", ")}`);
    Message.error(`  ${path.relative(this.projectDir, platformDir)} is generated on every build and is not checked in.`);
    Message.error("  Re-run the build so 'arkui3 tool generate-plugins' recreates it.");
    process.exit(1);
  }

  async launch(options: RunnerRunOptions): Promise<void> {
    this.checkHostPlatform();
    const mode = this.buildMode(options);
    const arch = this.targetArch(options);
    const binary = this.nativeBin(mode, arch);
    if (!fs.existsSync(binary)) {
      Message.error(`[${this.name}] launcher binary not found: ${binary} (run without --no-build first)`);
      process.exit(1);
    }

    this.info("Launching ...");
    // The bundle is self-contained: lib/ resolves through the binary's
    // rpath/runpath ($ORIGIN/lib on linux, @executable_path/lib on macos);
    // cwd stays the project dir so app-relative reads keep working. The app
    // reads ARKUI3_ASSETS_DIR for its asset root (DataLoader); it needs
    // nothing SDK-related at runtime, so the CLI's SDK_ROOT is not exported.
    const env: NodeJS.ProcessEnv = {
      ...process.env,
      ARKUI3_ASSETS_DIR: path.join(this.bundleDir(mode, arch), "assets"),
    };
    if (options.headless) {
      env.ARKUI_HEADLESS = "1";
    }

    await runCommand(binary, [], { cwd: this.projectDir, env });

    this.success("Launched successfully");
  }
}

/**
 * The plugin names in a generated `generated_plugins.cmake`.
 *
 * Only the `set(ARKUI_PLUGIN_LIST ...)` block holds them — the file also quotes
 * the target names it expects from each plugin (`"<id>_plugin"`) in the comment
 * above it, so quoting is not on its own enough to find them.
 */
function parsePluginList(content: string): string[] {
  const block = /set\(ARKUI_PLUGIN_LIST([\s\S]*?)\)/.exec(content);
  if (block === null) {
    return [];
  }
  const names: string[] = [];
  const quoted = /"([^"]+)"/g;
  let match: RegExpExecArray | null;
  while ((match = quoted.exec(block[1])) !== null) {
    names.push(match[1]);
  }
  return names;
}
