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
import { discoverArktsProject, packageRoots } from "../../utils/arkts-project";
import { bundlePlatformResources } from "../../utils/platform-bundle";
import { Message } from "../../utils/message";
import { resolvePandaSdk } from "../../utils/sdkRoot";
import { SUPPORTED_TARGET_ARCHES, hostArch, resolveTargetArch } from "../../utils/target-arch";
import { collectTags } from "../../runners/runner";

const SUPPORTED_PLATFORMS = ["linux", "macos"];

/** The framework package that ships the desktop launcher and its headers. */
const FRAMEWORK_PACKAGE = "arktsx.ui";

/** Headers the framework exposes to applications (the cmake ephemeral tree). */
const FRAMEWORK_HEADERS = ["launcher.h"];

/**
 * Panda host-tools directory that ships the runtime slice for a platform/arch,
 * and the extension of its shared libraries. The darwin SDK ships only the
 * arm64 slice today (`@panda/sdk-darwin`); an x64 entry is a table row away
 * once it exists. A missing entry is what rejects the platform/arch pair.
 */
const PANDA_RUNTIME_SLICES: Record<string, Record<string, string>> = {
  linux: { x64: "linux_host_tools", arm64: "linux_arm64_host_tools" },
  macos: { arm64: "macos_arm64_host_tools" },
};

const LIBRARY_EXTENSIONS: Record<string, string> = {
  linux: ".so",
  macos: ".dylib",
};

/** Architectures a platform's bundle can be assembled for (mirrors the slices). */
function supportedAssembleArches(platform: string): string[] {
  return Object.keys(PANDA_RUNTIME_SLICES[platform] ?? {});
}

/**
 * Registers `arkui3 tool assemble <project_dir> <out_dir> --platform <p> [--arch <a>]`.
 *
 * The platform cmake build's assemble action (arkui/CMakeLists.txt →
 * `arkui3_assemble`) runs this to populate the build tree the CMake files
 * expect (linux layout; macos mirrors it with `.dylib` runtime libraries):
 *
 *   <out_dir>/assets/abc/*.abc + <out_dir>/assets/resources/...  (bundle pipeline)
 *   <out_dir>/lib/*.so                                           (hooks + Panda runtime)
 *   <project>/platforms/<os>/arkui/ephemeral/arkui_<os>/*.h      (framework headers)
 *
 * Keeping this in the tool (rather than in CMake) mirrors Flutter's
 * `flutter assemble`: cmake owns ordering, the SDK owns the layout.
 */
export function registerAssemble(parent: Command): void {
  parent
    .command("assemble")
    .description("Stage ArkTS assets, ephemeral headers and the Panda runtime for a platform cmake build")
    .option("-p, --platform <platform>", `Target platform (${SUPPORTED_PLATFORMS.join("|")})`, "linux")
    .option("-a, --arch <arch>", "Target architecture (default: the host)", hostArch())
    .option("--tag <name>", "Build tag selecting variant native assets (repeatable, e.g. headless)", collectTags, [])
    .argument("<project_dir>", "Path to the ArkTS project")
    .argument("<out_dir>", "CMAKE_BINARY_DIR of the platform build")
    .action(async (projectDirArg: string, outDirArg: string, options: { platform: string; arch: string; tag: string[] }) => {
      const platform = options.platform ?? "linux";
      if (!SUPPORTED_PLATFORMS.includes(platform)) {
        Message.error(
          `assemble: platform "${platform}" is not supported yet (only ${SUPPORTED_PLATFORMS.join(", ")})`,
        );
        process.exit(1);
      }
      const arch = resolveTargetArch(options.arch);
      if (!SUPPORTED_TARGET_ARCHES.includes(arch)) {
        Message.error(
          `assemble: architecture "${arch}" is not supported for ${platform} (supported: ${SUPPORTED_TARGET_ARCHES.join(", ")})`,
        );
        process.exit(1);
      }
      if (!supportedAssembleArches(platform).includes(arch)) {
        Message.error(
          `assemble: ${platform}/${arch} has no Panda runtime slice ` +
            `(available: ${supportedAssembleArches(platform).join(", ") || "none"}); ` +
            `an x64 macOS slice needs a macos_x64_host_tools Panda SDK — see macOS_Support.md`,
        );
        process.exit(1);
      }
      // Native modules are host-built today: the SDK (and the in-repo packages)
      // ship their `build/` libraries for the host only and hook/build.yml
      // declares the host paths. Refuse to stage a bundle the linker cannot
      // produce rather than failing with a confused compiler error. Replace
      // this with a per-artifact check once cross-builds exist.
      const host = hostArch();
      if (arch !== host) {
        Message.error(
          `assemble: ${platform}/${arch} native modules are not built yet (host ${host} only); ` +
            `cross-arch bundles need per-arch native builds declared in hook/build.yml — ` +
            `see ${platform === "linux" ? "Linux_Desktop.md" : "macOS_Support.md"}`,
        );
        process.exit(1);
      }

      const projectDir = path.resolve(projectDirArg);
      const outDir = path.resolve(outDirArg);

      // The desktop runner exports ARKUI3_BUILD_TAGS for the cmake build, since
      // the assemble action is spawned from inside it; explicit --tag wins.
      const envTags = (process.env.ARKUI3_BUILD_TAGS ?? "")
        .split(",")
        .map((tag) => tag.trim())
        .filter((tag) => tag.length > 0);
      const tags = options.tag && options.tag.length > 0 ? options.tag : envTags;

      await bundlePlatformResources({ projectDir, outDir, platform, arch, tags });
      stageFrameworkHeaders(projectDir, platform);
      stagePandaRuntime(outDir, platform, arch);

      Message.success(`Assembled ${platform}/${arch} application tree in ${outDir}`);
    });
}

/**
 * Copy the framework's public headers into the source-tree ephemeral directory
 * runner/main.cc includes from. The framework package is resolved through
 * package_config.json (it is part of every application's closure).
 */
function stageFrameworkHeaders(projectDir: string, platform: string): void {
  const project = discoverArktsProject(projectDir);
  const frameworkRoot = packageRoots(project).get(FRAMEWORK_PACKAGE);
  if (frameworkRoot === undefined) {
    throw new Error(
      `package_config.json has no rootUri for '${FRAMEWORK_PACKAGE}'; cannot stage framework headers`,
    );
  }

  const sourceDir = path.join(frameworkRoot, "platforms", platform);
  const destDir = path.join(projectDir, "platforms", platform, "arkui", "ephemeral", `arkui_${platform}`);
  fs.mkdirSync(destDir, { recursive: true });

  for (const header of FRAMEWORK_HEADERS) {
    const source = path.join(sourceDir, header);
    if (!fs.existsSync(source)) {
      throw new Error(`expected framework header not found: ${source}`);
    }
    const destination = path.join(destDir, header);
    const unchanged =
      fs.existsSync(destination) &&
      fs.readFileSync(source).equals(fs.readFileSync(destination));
    if (!unchanged) {
      fs.copyFileSync(source, destination);
    }
    Message.info(`  ${header} -> ${path.relative(projectDir, destination)}`);
  }
}

/**
 * Stage the Panda runtime shared libraries next to the application's own native
 * modules. On linux the launcher links `libarkruntime.so` by name and its ~20
 * siblings resolve through the bundle's `$ORIGIN/lib` RUNPATH; on macos the
 * loader dlopens `<bundle>/lib/libarkruntime.dylib` (the darwin host tools ship
 * `.dylib`) and the siblings resolve through its `@loader_path/.` rpath. Either
 * way the whole host tools lib directory travels with the application
 * (pack.mjs bundles the same set).
 */
function stagePandaRuntime(outDir: string, platform: string, arch: string): void {
  const slice = PANDA_RUNTIME_SLICES[platform]?.[arch];
  if (slice === undefined) {
    return;
  }

  const sourceDir = path.join(resolvePandaSdk(), slice, "lib");
  if (!fs.existsSync(sourceDir)) {
    throw new Error(
      `Panda runtime directory not found: ${sourceDir} (is the Panda SDK installed?)`,
    );
  }

  const extension = LIBRARY_EXTENSIONS[platform] ?? ".so";
  const libraries = fs.readdirSync(sourceDir).filter((file) => file.endsWith(extension));
  if (libraries.length === 0) {
    throw new Error(`no ${extension} libraries found in ${sourceDir}`);
  }

  const destinationDir = path.join(outDir, "lib");
  fs.mkdirSync(destinationDir, { recursive: true });
  for (const library of libraries) {
    fs.copyFileSync(path.join(sourceDir, library), path.join(destinationDir, library));
  }

  Message.info(
    `  staged ${libraries.length} Panda runtime libraries -> ${path.relative(outDir, destinationDir) || "."}`,
  );
}
