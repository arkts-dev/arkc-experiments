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
import {
  ArktsProject,
  collectPackageClosure,
  discoverArktsProject,
  packageRoots,
} from "../../utils/arkts-project";
import { Message } from "../../utils/message";
import { resolveSdkRoot } from "../../utils/sdkRoot";
import { runCommand } from "../../utils/spawn";
import { hostArch, resolveTargetArch } from "../../utils/target-arch";
import { toolchainPlatformId } from "../../utils/platform-bundle";

/** Platforms whose plugin files this command can generate. */
const SUPPORTED_PLATFORMS = ["linux", "macos"];

/**
 * The framework package: providing the desktop launcher, it is always part of
 * an application's closure, so its plugin must resolve for every build.
 */
const FRAMEWORK_PACKAGE = "arktsx.ui";

/**
 * Registers `arkui3 tool generate-plugins <project_dir> --platform <p> [--arch <a>]`.
 *
 * Mirrors the plugin-resolution half of Flutter's tool (`generated_plugins.cmake`
 * and the ephemeral symlink tree), using the ArkTS package graph:
 *
 *   1. read `.arkts_tool/package_graph.json` + `package_config.json`
 *      (following `workspace_ref.json` for workspace members),
 *   2. walk the closure of the project's arkts.yml root package (through the
 *      toolchain platform id — `darwin-macos` for macos),
 *   3. keep every package that ships a `platforms/<os>/CMakeLists.txt`,
 *   4. write `platforms/<os>/arkui/generated_plugins.cmake` (committed, the
 *      ARKUI_PLUGIN_LIST and the add_subdirectory/link/collect loop),
 *   5. write `platforms/<os>/arkui/ephemeral/generated_config.cmake`
 *      (ARKUI3_APP_ENTRY and the CLI command the cmake assemble action runs),
 *   6. refresh `platforms/<os>/arkui/ephemeral/.plugin_symlinks/<pkg>`
 *      symlinks to the resolved package roots.
 */
export function registerGeneratePlugins(parent: Command): void {
  parent
    .command("generate-plugins")
    .description("Generate platforms/<os>/arkui plugin files from package_graph.json")
    .option("-p, --platform <platform>", `Target platform (${SUPPORTED_PLATFORMS.join("|")})`, "linux")
    .option("-a, --arch <arch>", "Target architecture for generated_config (default: the host)", hostArch())
    .argument("<project_dir>", "Path to the ArkTS project")
    .action(async (projectDirArg: string, options: { platform: string; arch?: string }) => {
      const platform = options.platform ?? "linux";
      if (!SUPPORTED_PLATFORMS.includes(platform)) {
        Message.error(
          `generate-plugins: platform "${platform}" is not supported yet (only ${SUPPORTED_PLATFORMS.join(", ")})`,
        );
        process.exit(1);
      }

      const projectDir = path.resolve(projectDirArg);
      const project = await discoverWithInstall(projectDir);
      const roots = packageRoots(project);

      // The closure walk keys off the toolchain's platform vocabulary
      // (`darwin-macos` for macos); the generated files and package
      // directories keep the CLI name (`platforms/macos`).
      const pluginNames = collectPackageClosure(project.packageGraph, project.name, toolchainPlatformId(platform))
        .map((entry) => entry.name)
        .filter((name) => name !== project.name)
        .filter((name) => {
          const root = roots.get(name);
          return root !== undefined && fs.existsSync(path.join(root, "platforms", platform, "CMakeLists.txt"));
        });

      if (!pluginNames.includes(FRAMEWORK_PACKAGE)) {
        Message.warning(
          `Framework package '${FRAMEWORK_PACKAGE}' has no platforms/${platform}/CMakeLists.txt — ` +
            `the application launcher will not be built`,
        );
      }

      const arkuiDir = path.join(projectDir, "platforms", platform, "arkui");
      const ephemeralDir = path.join(arkuiDir, "ephemeral");
      fs.mkdirSync(ephemeralDir, { recursive: true });

      writeGeneratedPlugins(path.join(arkuiDir, "generated_plugins.cmake"), platform, pluginNames);
      writeGeneratedConfig(
        path.join(ephemeralDir, "generated_config.cmake"),
        project.name,
        resolveTargetArch(options.arch),
      );
      writePluginSymlinks(path.join(ephemeralDir, ".plugin_symlinks"), pluginNames, roots);

      const rendered = pluginNames.length > 0 ? pluginNames.join(", ") : "(none)";
      Message.success(`Generated ${path.relative(projectDir, path.join(arkuiDir, "generated_plugins.cmake"))}`);
      Message.info(`  plugins: ${rendered}`);
    });
}

/**
 * The package graph is produced by any `arkts` toolchain run. Freshly created
 * projects have none, so fall back to installing dependencies once before
 * re-reading the metadata.
 */
async function discoverWithInstall(projectDir: string): Promise<ArktsProject> {
  try {
    return discoverArktsProject(projectDir);
  } catch (e: unknown) {
    const reason = e instanceof Error ? e.message : String(e);
    Message.info(`Package metadata unavailable (${reason}); running 'arkts apm install' ...`);
    await runCommand(path.join(resolveSdkRoot(), "bin", "arkts"), ["apm", "install"], {
      cwd: projectDir,
    });
    return discoverArktsProject(projectDir);
  }
}

/** CMake-escape a value for a double-quoted set(): forward slashes, no quotes. */
function cmakeValue(value: string): string {
  return value.replaceAll("\\", "/").replaceAll(`"`, `\\"`);
}

function writeGeneratedPlugins(
  file: string,
  platform: string,
  pluginNames: string[],
): void {
  const list = pluginNames.map((name) => `  "${name}"`).join("\n");
  const content = `# This file is generated by \`arkui3 tool generate-plugins\` — do not edit.
# It is regenerated from .arkts_tool/package_graph.json on every \`arkui3 build\`.
#
# Each listed package resolves through arkui/ephemeral/.plugin_symlinks/<package>
# and must provide, in its platforms/${platform}/CMakeLists.txt:
#   <id>_plugin             — a linkable target (INTERFACE when it has no code)
#   <id>_bundled_libraries  — optional prebuilt libraries to bundle (dlopened;
#                             shared/module plugin targets are bundled
#                             automatically through their target file).
#                             Set it with PARENT_SCOPE from the plugin file.

set(ARKUI_PLUGIN_LIST
${list}
)

if(NOT ARKUI_PLUGIN_LIST)
  message(WARNING
    "ARKUI_PLUGIN_LIST is empty — run 'arkui3 build' to regenerate arkui/generated_plugins.cmake")
endif()

set(PLUGIN_BUNDLED_LIBRARIES)
set(PLUGIN_LINKED_LIBRARIES)

foreach(plugin \${ARKUI_PLUGIN_LIST})
  string(MAKE_C_IDENTIFIER "\${plugin}" plugin_id)

  # arkui/ephemeral/ is generated on every build and is not checked in, while
  # this file is. A build that never regenerated it — a fresh clone, a clean
  # that swept ignored files, or a CLI too old to have 'generate-plugins' at
  # all — leaves the list above naming plugins whose sources do not exist.
  # Say so here. add_subdirectory would otherwise report the missing directory
  # as its first error, and the follow-on "does not define the target" as its
  # second, naming a path that reads like a typo rather than a tree that was
  # never built.
  set(plugin_dir
    "\${CMAKE_CURRENT_SOURCE_DIR}/arkui/ephemeral/.plugin_symlinks/\${plugin}/platforms/${platform}")
  if(NOT EXISTS "\${plugin_dir}/CMakeLists.txt")
    message(FATAL_ERROR
      "Plugin '\${plugin}' has no platforms/${platform}/CMakeLists.txt at \${plugin_dir}. "
      "arkui/ephemeral/ is generated by 'arkui3 build' and is not checked in, so re-run the build "
      "to regenerate it.")
  endif()

  add_subdirectory(
    "\${plugin_dir}"
    "\${CMAKE_CURRENT_BINARY_DIR}/plugins/\${plugin_id}")

  if(NOT TARGET \${plugin_id}_plugin)
    message(FATAL_ERROR "Plugin '\${plugin}' does not define the target '\${plugin_id}_plugin'")
  endif()
  target_link_libraries(\${BINARY_NAME} PRIVATE \${plugin_id}_plugin)

  get_target_property(_plugin_type \${plugin_id}_plugin TYPE)
  if(_plugin_type STREQUAL "SHARED_LIBRARY" OR _plugin_type STREQUAL "MODULE_LIBRARY")
    list(APPEND PLUGIN_BUNDLED_LIBRARIES $<TARGET_FILE:\${plugin_id}_plugin>)
    list(APPEND PLUGIN_LINKED_LIBRARIES $<TARGET_FILE:\${plugin_id}_plugin>)
  endif()
  if(DEFINED \${plugin_id}_bundled_libraries)
    list(APPEND PLUGIN_BUNDLED_LIBRARIES \${\${plugin_id}_bundled_libraries})
  endif()
endforeach()

# macOS: dyld resolves a linked plugin by the LC_ID install name baked into the
# module (@rpath/<name>.dylib) while both the file and the VM's dlopen name are
# .so. A same-directory symlink gives both names one image; a copy would be
# loaded twice (duplicate ANI registries). The symlink may be created before the
# library is installed — file(CREATE_LINK) tolerates a dangling target.
if(APPLE AND PLUGIN_LINKED_LIBRARIES)
  install(CODE "set(PLUGIN_LINKED_LIBRARIES \\"\${PLUGIN_LINKED_LIBRARIES}\\")")
  install(CODE [[
    foreach(_lib \${PLUGIN_LINKED_LIBRARIES})
      get_filename_component(_name "\${_lib}" NAME)
      string(REGEX REPLACE "[.]so$" ".dylib" _alias "\${_name}")
      if(NOT _alias STREQUAL _name)
        file(CREATE_LINK "\${_name}" "\${CMAKE_INSTALL_PREFIX}/lib/\${_alias}" SYMBOLIC)
      endif()
    endforeach()
  ]])
endif()
`;
  fs.writeFileSync(file, content, "utf-8");
}

function writeGeneratedConfig(file: string, rootPackageName: string, arch: string): void {
  const content = `# This file is generated by \`arkui3 tool generate-plugins\` — do not edit.
# Values that depend on the CLI invocation rather than the project sources.

# Module-level main() entry point run by the framework launcher.
set(ARKUI3_APP_ENTRY "${rootPackageName}.main")

# Host default; a cross toolchain sets this before the file is included.
if(NOT DEFINED ARKUI3_TARGET_ARCH)
  set(ARKUI3_TARGET_ARCH "${cmakeValue(arch)}")
endif()

# Command prefix that runs this SDK's CLI, used by the arkui3_assemble target.
set(ARKUI3_TOOL_COMMAND "${resolveToolCommand().map(cmakeValue).join(";")}")
`;
  fs.writeFileSync(file, content, "utf-8");
}

/**
 * Absolute command prefix that runs the arkui3 CLI from the build tree.
 * Mirrors Runner.cliEntry: SDK layouts ship a `bin/arkui3` wrapper; the dev
 * layout resolves through `arktsx/sdk/cli` (executed by node).
 */
function resolveToolCommand(): string[] {
  const sdkRoot = resolveSdkRoot();
  const wrapper = path.join(sdkRoot, "bin", "arkui3");
  if (fs.existsSync(wrapper)) {
    return [wrapper];
  }
  for (const cliDir of [path.join(sdkRoot, "arktsx", "sdk", "cli"), path.join(sdkRoot, "cli")]) {
    if (fs.existsSync(cliDir)) {
      return [process.execPath, cliDir];
    }
  }
  return ["arkui3"];
}

function writePluginSymlinks(
  linksDir: string,
  pluginNames: string[],
  roots: Map<string, string>,
): void {
  fs.mkdirSync(linksDir, { recursive: true });

  // Package names may contain path separators (@koalaui/x); keep an entry that
  // is an ancestor of an expected link, drop everything else as stale.
  for (const entry of fs.readdirSync(linksDir)) {
    const kept = pluginNames.some((name) => name === entry || name.startsWith(entry + "/"));
    if (!kept) {
      fs.rmSync(path.join(linksDir, entry), { recursive: true, force: true });
    }
  }

  for (const name of pluginNames) {
    const target = roots.get(name);
    if (target === undefined) {
      throw new Error(`package_graph.json lists '${name}' but package_config.json has no rootUri for it`);
    }
    const link = path.join(linksDir, name);
    fs.mkdirSync(path.dirname(link), { recursive: true });
    fs.rmSync(link, { recursive: true, force: true });
    fs.symlinkSync(target, link, "dir");
  }
}
