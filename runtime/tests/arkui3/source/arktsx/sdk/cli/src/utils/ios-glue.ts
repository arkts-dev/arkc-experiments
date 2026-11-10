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
 * Per-build glue for the checked-in iOS Runner project.
 *
 * The Runner.xcodeproj is fixed (see templates/runner/Runner.yml); everything
 * app- and SDK-specific is written here, into `<project>/platforms/ios/Generated/`:
 *
 *   - `ArktsGenerated.xcconfig` — the build settings the project's base
 *     configuration references: the ArkTS entry point define, the Arkui3Framework
 *     search/link paths, and the header search paths.
 *   - `embed-arkts.sh` — the Runner's single pre-build script: copies the Panda
 *     VM dylibs, the hook-staged native assets and the .abc bytecode into the
 *     app bundle, then signs the natives for device builds.
 *   - `native_assets.json` — an informational manifest of what was listed.
 *
 * Unlike `project.yml`, which xcodegen resolved when the project was generated,
 * these files are produced by `arkui3 build -p ios` on every build, so they can
 * resolve the SDK layout (checkout vs assembled SDK) and the app's package graph
 * at generation time. xcodegen is not needed to build an app.
 */

import * as fs from "fs";
import * as path from "path";

/**
 * The native module implementing the Engine C++ API that the framework's static
 * archive calls; the linker needs it, and its install_name is already
 * `@rpath/libGraphicsNativeModule.so`. See `renderXcconfig`.
 */
const ENGINE_MODULE = "libGraphicsNativeModule.so";

export interface IosGlueOptions {
  /** Application root, i.e. the directory holding `arkts.yml`. */
  projectDir: string;
  /** SDK root (`Runner.SDK_ROOT`): a checkout's `arktsx/sdk` or an installed SDK. */
  sdkRoot: string;
  /** Simulator build (`darwin-ios-simulator`) vs device build (`darwin-ios`). */
  simulator: boolean;
  /** Bundle display name (Info.plist `CFBundleName`), used for logging only. */
  appName: string;
  /** Bundle identifier (Info.plist `CFBundleIdentifier`), used in the manifest. */
  bundleId: string;
}

export interface IosGlueInfo {
  generatedDir: string;
  xcconfig: string;
  embedScript: string;
  manifest: string;
  hookAssets: string[];
  abcFiles: string[];
}

/**
 * The `arktsx` packages directory the framework and the native modules live in.
 *
 * Both layouts keep it beside the SDK tool root rather than inside it:
 * a git checkout resolves `arktsx/sdk` as the SDK root (`arktsx/framework` one
 * level up), an assembled SDK resolves the SDK root itself (`<sdk>/arktsx`).
 */
export function resolveSdkArktsxDir(sdkRoot: string): string {
  const candidates = [path.join(sdkRoot, "arktsx"), path.resolve(sdkRoot, "..")];
  for (const candidate of candidates) {
    if (fs.existsSync(path.join(candidate, "framework"))) return candidate;
  }
  return candidates[0];
}

/**
 * The app's ArkTS entry class lives in the checked-in per-configuration
 * xcconfig (Flutter's `Debug.xcconfig`/`Release.xcconfig` pattern). The SDK
 * template ships `{{appEntryClass}}`, which `arkui3 create` replaces; the
 * generated xcconfig expands the setting into the preprocessor define.
 * Fail here, precisely, when it is missing or empty.
 */
function readRunnerAppEntry(iosDir: string): string {
  const candidates = ["Debug.xcconfig", "Release.xcconfig"].map((name) =>
    path.join(iosDir, "Config", name),
  );
  for (const candidate of candidates) {
    let content: string;
    try {
      content = fs.readFileSync(candidate, "utf-8");
    } catch {
      continue;
    }
    const match = content.match(/^\s*ARKUI3_APP_ENTRY\s*=\s*(\S+)\s*$/m);
    if (match) return match[1];
  }
  throw new Error(
    `no ARKUI3_APP_ENTRY in ${path.join(iosDir, "Config", "{Debug,Release}.xcconfig")}\n` +
      "  set it to the ArkTS entry class, e.g. arktsx.ui.demo.main.DemoLauncher",
  );
}

/**
 * The app's product name: Info.plist `CFBundleName` (the value the old flow read
 * from `project.yml`), falling back to the project directory's basename.
 */
export function readIosAppName(projectDir: string): string {
  try {
    const content = fs.readFileSync(
      path.join(projectDir, "platforms", "ios", "Resources", "Info.plist"),
      "utf-8",
    );
    const match = content.match(/<key>CFBundleName<\/key>\s*<string>([^<]+)<\/string>/);
    if (match && match[1].trim().length > 0) return match[1].trim();
  } catch {
    // fall through to the directory name
  }
  return path.basename(projectDir);
}

/** Write the glue files for one build and report what was listed. */
export function writeIosGlue(options: IosGlueOptions): IosGlueInfo {
  const iosDir = path.join(options.projectDir, "platforms", "ios");
  const appEntry = readRunnerAppEntry(iosDir);
  const generatedDir = path.join(iosDir, "Generated");
  const sdkArktsx = resolveSdkArktsxDir(options.sdkRoot);
  const slice = options.simulator ? "ios-arm64-simulator" : "ios-arm64";
  const sdk = options.simulator ? "iphonesimulator" : "iphoneos";

  const frameworkXcf = path.join(
    sdkArktsx, "framework", "platforms", "ios", "build", "Arkui3Framework.xcframework",
  );
  if (!fs.existsSync(frameworkXcf)) {
    throw new Error(
      `Arkui3Framework.xcframework not found at ${frameworkXcf}\n` +
        "  build the engine first: bash arktsx/framework/platforms/ios/build_xcframework.sh\n" +
        "  each package's natives come from its own npm run compile:native:darwin-ios -C arktsx/<pkg>",
    );
  }

  fs.mkdirSync(generatedDir, { recursive: true });

  const hookAssetsDir = path.join(iosDir, "build", sdk, "native_assets");
  const hookAssets = listFiles(hookAssetsDir, ".so");
  const abcFiles = listFiles(path.join(options.projectDir, "build", "ios"), ".abc");

  // The engine's link-time provider: `arktsx.graphics` declares it in
  // `hook/build.yml` and the collector staged it above. Never link without it —
  // the framework's Engine C++ symbols would stay unresolved; fail with the
  // package and the staging location instead. The staged path is absolute and
  // already on disk here.
  const engineLib = hookAssets.find((asset) => path.basename(asset) === ENGINE_MODULE);
  if (engineLib === undefined) {
    throw new Error(
      `${ENGINE_MODULE} not staged in ${hookAssetsDir}\n` +
        "  arktsx.graphics provides the engine's link-time symbols; build its iOS natives:\n" +
        "  npm run compile:native:darwin-ios -C arktsx/graphics   (device slice; add darwin-ios-simulator-arm64 for the simulator)",
    );
  }

  // The linker resolves `-framework Arkui3Framework` against a framework
  // wrapper; the engine ships as a static library in an xcframework, so build
  // the wrapper in the app's Generated/ tree (never in the SDK).
  writeFrameworkWrapper(generatedDir, frameworkXcf, slice);

  const xcconfig = path.join(generatedDir, "ArktsGenerated.xcconfig");
  fs.writeFileSync(xcconfig, renderXcconfig(options, sdkArktsx, frameworkXcf, slice, engineLib));

  const embedScript = path.join(generatedDir, "embed-arkts.sh");
  fs.writeFileSync(embedScript, renderEmbedScript({
    frameworkXcf,
    hookAssetsDir,
    abcFiles,
  }), { mode: 0o755 });
  fs.chmodSync(embedScript, 0o755);

  const manifest = path.join(generatedDir, "native_assets.json");
  fs.writeFileSync(manifest, JSON.stringify({
    appName: options.appName,
    bundleId: options.bundleId,
    appEntry,
    sdk,
    slice,
    hookAssets,
    abc: abcFiles,
  }, undefined, 2) + "\n");

  return { generatedDir, xcconfig, embedScript, manifest, hookAssets, abcFiles };
}

/** Files of `dir` with the given extension, sorted; empty when it is absent. */
function listFiles(dir: string, extension: string): string[] {
  try {
    return fs.readdirSync(dir)
      .filter((name) => name.endsWith(extension))
      .sort()
      .map((name) => path.join(dir, name));
  } catch {
    return [];
  }
}

/**
 * Create `Generated/frameworks/Arkui3Framework.framework/` with a binary symlink
 * to the selected slice's static library and a headers symlink. The xcconfig
 * puts this directory on `FRAMEWORK_SEARCH_PATHS` so `-framework Arkui3Framework`
 * resolves; the first slice selected wins, matching this build's SDK.
 */
function writeFrameworkWrapper(generatedDir: string, frameworkXcf: string, slice: string): void {
  const wrapper = path.join(generatedDir, "frameworks", "Arkui3Framework.framework");
  fs.rmSync(path.dirname(wrapper), { recursive: true, force: true });
  fs.mkdirSync(wrapper, { recursive: true });
  const sliceDir = path.join(frameworkXcf, slice);
  fs.symlinkSync(path.join(sliceDir, "libArkui3Framework.a"), path.join(wrapper, "Arkui3Framework"));
  if (fs.existsSync(path.join(sliceDir, "Headers"))) {
    fs.symlinkSync(path.join(sliceDir, "Headers"), path.join(wrapper, "Headers"));
  }
}

/** Absolute path of the `@koalaui/interop` C++ include root. */
function resolveInteropCppDir(sdkRoot: string, sdkArktsx: string): string {
  const candidates = [
    path.resolve(sdkRoot, "..", "..", "node_modules", "@koalaui", "interop", "src", "cpp"),
    path.join(sdkRoot, "node_modules", "@koalaui", "interop", "src", "cpp"),
    path.resolve(sdkArktsx, "..", "node_modules", "@koalaui", "interop", "src", "cpp"),
  ];
  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) return candidate;
  }
  return candidates[0];
}

function renderXcconfig(
  options: IosGlueOptions,
  sdkArktsx: string,
  frameworkXcf: string,
  slice: string,
  engineLib: string,
): string {
  const interopCpp = resolveInteropCppDir(options.sdkRoot, sdkArktsx);
  const headers = path.join(frameworkXcf, slice, "Headers", "Arkui3Framework");
  // Arkui3Framework is a static archive whose Arkui3ViewController/AppDelegate
  // objects call the Engine C++ API, implemented by the graphics native module.
  // Link the staged hook asset so those symbols have a link-time provider (the
  // build fails before this point when `arktsx/graphics` did not provide it).
  // Its install_name is already `@rpath/libGraphicsNativeModule.so`, and the
  // embed script copies it under that name. All other native modules are loaded
  // by the VM at runtime.
  const otherLdFlags = [
    "$(inherited)",
    "-framework Arkui3Framework",
    `"${engineLib}"`,
  ].join(" ");
  return [
    "// Generated by `arkui3 build -p ios` — do not edit; rewritten on every build.",
    "// SDK paths for the checked-in Runner.xcodeproj. The ArkTS entry point comes",
    "// from the project's own ARKUI3_APP_ENTRY setting, so the project stays",
    "// identical across apps and SDK layouts.",
    `ARKUI3_SDK_ARKTSX = ${sdkArktsx}`,
    "",
    // The `\"` pairs survive the xcconfig parser and become the quotes around
    // the string literal in the compiler's -D flag.
    "GCC_PREPROCESSOR_DEFINITIONS = $(inherited) KOALA_IOS ARKUI3_APP_ENTRY=\\\"$(ARKUI3_APP_ENTRY)\\\"",
    "FRAMEWORK_SEARCH_PATHS = $(inherited) \"$(ARKUI3_SDK_ARKTSX)/framework/platforms/ios/build\" \"$(SRCROOT)/Generated/frameworks\"",
    `OTHER_LDFLAGS = ${otherLdFlags}`,
    `HEADER_SEARCH_PATHS = $(inherited) "$(SRCROOT)/src" "$(ARKUI3_SDK_ARKTSX)/graphics/src/cpp" "${interopCpp}" "${path.join(interopCpp, "types")}" "${headers}"`,
    "",
  ].join("\n");
}

/** Quote one word for POSIX shell (single quotes, `'\''` for embedded ones). */
function shq(value: string): string {
  return `'${value.replace(/'/g, `'\\''`)}'`;
}

function arrayOf(name: string, values: string[]): string {
  if (values.length === 0) return `${name}=()`;
  return [`${name}=(`, ...values.map((value) => `  ${shq(value)}`), ")"].join("\n");
}

function renderEmbedScript(options: {
  frameworkXcf: string;
  hookAssetsDir: string;
  abcFiles: string[];
}): string {
  const lines: string[] = [
    "#!/bin/bash",
    "# Generated by `arkui3 build -p ios` — do not edit; rewritten on every build.",
    "#",
    "# The Runner's single pre-build phase: copies the runtime libraries and the",
    "# .abc bytecode into the app bundle, then signs the natives for device builds.",
    "set -euo pipefail",
    "",
    'if [ "${PLATFORM_NAME:-}" = "iphonesimulator" ]; then',
    '    SLICE="ios-arm64-simulator"',
    "else",
    '    SLICE="ios-arm64"',
    "fi",
    "",
    'FRAMEWORKS_DIR="${BUILT_PRODUCTS_DIR}/${FRAMEWORKS_FOLDER_PATH}"',
    'ABC_DIR="${BUILT_PRODUCTS_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/abc"',
    'mkdir -p "$FRAMEWORKS_DIR" "$ABC_DIR"',
    "",
    `ARKUI3_FRAMEWORK_XCF=${shq(options.frameworkXcf)}`,
    'if [ ! -d "$ARKUI3_FRAMEWORK_XCF" ]; then',
    '    echo "error: Arkui3Framework.xcframework not found: $ARKUI3_FRAMEWORK_XCF" >&2',
    '    echo "error: build the iOS engine artifacts, then re-run \'arkui3 build -p ios\'" >&2',
    "    exit 1",
    "fi",
    "",
    "# 1. Panda VM dylibs. They are loaded by dyld and keep their .dylib names.",
    'PANDA_LIBS_DIR="$ARKUI3_FRAMEWORK_XCF/$SLICE/Libraries"',
    'for lib in "$PANDA_LIBS_DIR"/*.dylib; do',
    '    [ -e "$lib" ] || continue',
    '    cp -f "$lib" "$FRAMEWORKS_DIR/"',
    '    echo "  dylib: $(basename "$lib")"',
    "done",
    "",
    "# 2. Hook-staged native assets: the `.so` libraries declared in the package",
    "#    graph's hook/build.yml and collected before the build.",
    `HOOK_ASSETS_DIR=${shq(options.hookAssetsDir)}`,
    'if [ -d "$HOOK_ASSETS_DIR" ]; then',
    '    for asset in "$HOOK_ASSETS_DIR"/*.so; do',
    '        [ -e "$asset" ] || continue',
    '        cp -f "$asset" "$FRAMEWORKS_DIR/"',
    '        echo "  hook: $(basename "$asset")"',
    "    done",
    "fi",
    "",
    "# 3. .abc bytecode: the app plus the runtime's etsstdlib.",
    arrayOf("ABC_SOURCES", options.abcFiles),
    `ABC_COUNT=${options.abcFiles.length}`,
    "i=0",
    'while [ "$i" -lt "$ABC_COUNT" ]; do',
    '    cp -f "${ABC_SOURCES[$i]}" "$ABC_DIR/"',
    '    echo "  abc: $(basename "${ABC_SOURCES[$i]}")"',
    "    i=$((i + 1))",
    "done",
    'ETSSTDLIB_ABC="$ARKUI3_FRAMEWORK_XCF/$SLICE/Resources/etsstdlib.abc"',
    'if [ -f "$ETSSTDLIB_ABC" ]; then',
    '    cp -f "$ETSSTDLIB_ABC" "$ABC_DIR/"',
    '    echo "  abc: etsstdlib.abc"',
    "else",
    '    echo "  warning: etsstdlib.abc not found: $ETSSTDLIB_ABC" >&2',
    "fi",
    "",
    "# 4. Sign the natives for device builds; the simulator does not need it.",
    'if [ "${PLATFORM_NAME:-}" = "iphonesimulator" ]; then',
    '    echo "  signing: simulator, skipped"',
    'elif [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then',
    '    for lib in "$FRAMEWORKS_DIR"/*.so "$FRAMEWORKS_DIR"/*.dylib; do',
    '        [ -e "$lib" ] || continue',
    '        codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --timestamp=none "$lib"',
    '        echo "  signed: $(basename "$lib")"',
    "    done",
    "else",
    '    echo "  signing: no identity, skipped"',
    "fi",
    "",
  ];
  return lines.join("\n");
}
