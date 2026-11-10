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

import fs from "fs"
import path from "path"
import url from "url"
import { createHash } from "crypto"
import { execSync } from "child_process"
import { parseArgs } from "node:util"
import { exit } from "process"
import * as yaml from "js-yaml"
import * as minimatchPkg from "minimatch"
// minimatch ships as CJS in some installs and ESM in others (v5 vs v9/v10) —
// handle both by preferring the named export and falling back to `default`.
const minimatch = minimatchPkg.minimatch ?? minimatchPkg.default ?? minimatchPkg
import { stageOssNotices } from "../../scripts/oss-notices.mjs"

const __dirname = path.dirname(url.fileURLToPath(import.meta.url));

const ROOT = path.resolve(__dirname, "..");
const REPO_ROOT = path.resolve(ROOT, "..");

const PKG_CONFIG = path.join(REPO_ROOT, ".arkts_tool", "package_config.json");

const SDK_PACKAGES_EXCLUDE = [
    "**/tools/ohos/sdk",
    "**/tools/ohos/tools",
    "**/tools/storage/gitlab",
    "**/framework/platforms/ohos/har-builder",
    "**/sdk/bin",
    "**/sdk/cache",
    "**/android/sdk/build",
    "**/android/sdk/.cxx",
    "**/android-plugin/build",
    "**/android-plugin/.gradle",
    "**/android-plugin/.kotlin",
    "**/ohos-plugin/src",
    "**/ohos-plugin/node_modules",
    "**/platforms/android/build",
    "**/platforms/android/.cxx",
    "**/platforms/android/.gradle",
    "**/platforms/android/.kotlin",
    "**/platforms/ohos/build",
    "**/skia/prebuilt",
    "**/glfw3-bin/prebuilt",
    "**/ncnn/prebuilt",
    "**/grasp/cli/node_modules",
    "**/grasp/server/node_modules",
    "**/third-party/skia",
    // The iOS runtime payload is the hook-declared .so under prebuilts/, not a
    // per-package xcframework; keep the directory out even when a stale checkout
    // still carries one. This also matches the framework's own
    // platforms/ios/build, where only the xcframework is re-included below
    // (DerivedData, Debug-*, include stay excluded).
    "arktsx/*/platforms/ios/build",
    "arktsx/framework/platforms/ios/build",
    // Native build intermediates — never a runtime artifact. The final .so is
    // installed to prebuilts/<target>/; the meson trees under build/<target>/
    // (.so.p object dirs, meson metadata, ninja/compile_commands) plus the ncnn
    // static libs above are build-time only. Shipping them pushes the SDK
    // artifact over GitLab's upload limit.
    // Anchored to arktsx/*/build/native: node_modules packages also carry a
    // node-gyp "build/native/" (e.g. @koalaui/libarkts's es2panda compiler),
    // which the SDK must keep — a bare **/build/native would strip them.
    "arktsx/*/build/native",
    "**/*.so.p",
    "**/meson-info",
    "**/meson-logs",
    "**/meson-private",
    "**/build.ninja",
    "**/compile_commands.json"
];

// overrides SDK_PACKAGES_EXCLUDE
const SDK_PACKAGES_INCLUDE = [
    // skia headers needed to compile arktsxcomponent (the ohos launcher)
    "**/skia/prebuilt/m152-2a9b593bab/Release-ohos-arm64-musl/include",
    "**/skia/prebuilt/m152-2a9b593bab/Release-ohos-arm64-musl/modules",
    "**/skia/prebuilt/m152-2a9b593bab/Release-ohos-arm64-musl/third_party",
    // The iOS runtime payload — every package's `prebuilts/darwin-ios*` .so, as
    // declared by hook/build.yml — ships with the rest of prebuilts/; no
    // re-include is needed.
    // The engine: the only thing kept from the framework's platform build
    // directory. Each slice carries the Panda VM dylibs (Libraries/) and
    // etsstdlib.abc (Resources/) the iOS app build needs; its Headers/ are
    // self-contained, so the excluded include/ tree is not needed.
    "arktsx/framework/platforms/ios/build/Arkui3Framework.xcframework"
]

/**
 * Return false for paths matching any SDK_PACKAGES_EXCLUDE glob.
 * Wildcards handle both the path itself and everything inside it.
 */
function sdkFilter(src) {
    const rel = path.relative(REPO_ROOT, src);
    if (rel.startsWith("..")) return true;

    // SDK_PACKAGES_INCLUDE overrides SDK_PACKAGES_EXCLUDE
    for (const pattern of SDK_PACKAGES_INCLUDE) {
        if (minimatch(rel, pattern, { dot: true })) return true;
        if (minimatch(rel, pattern + "/**", { dot: true })) return true;
    }

    for (const pattern of SDK_PACKAGES_EXCLUDE) {
        // Match the path itself (e.g. "**/build" matches "arktsx/foo/build")
        if (minimatch(rel, pattern, { dot: true })) {
            // Allow descent into directories that are ancestors of an include pattern,
            // otherwise cpSync never reaches the included paths.
            if (!isAncestorOfInclude(rel)) return false;
        }
        // Match everything inside it (e.g. "**/build/**" matches "arktsx/foo/build/bar")
        if (minimatch(rel, pattern + "/**", { dot: true })) {
            if (!isAncestorOfInclude(rel)) return false;
        }
    }
    return true;
}

/** Return true if `rel` is an ancestor directory of any SDK_PACKAGES_INCLUDE pattern. */
function isAncestorOfInclude(rel) {
    for (const pattern of SDK_PACKAGES_INCLUDE) {
        // Strip leading **/ to get the concrete path suffix
        const suffix = pattern.replace(/^\*\*\//, "");
        const parts = suffix.split("/");
        // Check if rel matches any prefix of the pattern. Most patterns spell a
        // concrete suffix (`endsWith`), but an include can also carry wildcard
        // segments — the skia header patterns under subprojects/ do — so the
        // prefix is minimatch'ed as well before cpSync filters file by file.
        for (let i = 1; i <= parts.length; i++) {
            const prefix = parts.slice(0, i).join("/");
            if (rel === prefix || rel.endsWith("/" + prefix)) return true;
            if (minimatch(rel, prefix, { dot: true })) return true;
        }
    }
    return false;
}

/** Transform a package name into a filesystem-safe directory name. */
function safeDirName(name) {
    // @koalaui/common → koalaui-common
    return name.replace(/^@/, "").replace(/\//g, "-");
}

/** Normalize arkts.yml: remove resolution, replace deps with "sdk". */
function normalizeArktsYml(ymlPath) {
    if (!fs.existsSync(ymlPath)) return;
    const raw = fs.readFileSync(ymlPath, "utf8");
    const doc = yaml.load(raw);
    if (!doc || typeof doc !== "object") return;
    if ("resolution" in doc) delete doc.resolution;
    for (const key of ["dependencies", "devDependencies"]) {
        const deps = doc[key];
        if (!deps || typeof deps !== "object") continue;
        for (const [depName, depVal] of Object.entries(deps)) {
            if (typeof depVal === "string" && depVal !== "sdk") {
                deps[depName] = "sdk";
            } else if (typeof depVal === "object" && depVal !== null) {
                if ("version" in depVal) {
                    depVal.version = "sdk";
                }
                if ("path" in depVal) {
                    deps[depName] = "sdk";
                }
            }
        }
    }
    fs.writeFileSync(ymlPath, yaml.dump(doc, { lineWidth: 120, noRefs: true }));
}

/**
 * Rewrite .ohconf.json in the SDK output to point SDK/CLT paths at the
 * user's home directory instead of the in-tree relative locations.
 */
function rewriteOhConf(ohConfPath) {
    if (!fs.existsSync(ohConfPath)) return false;
    const data = JSON.parse(fs.readFileSync(ohConfPath, "utf8"));
    data["sdk_path"] = "~/OpenHarmony/sdk";
    data["tools_path"] = "~/OpenHarmony/tools";
    fs.writeFileSync(ohConfPath, JSON.stringify(data, null, 4) + "\n");
    return true;
}

/** Get rootUri from package_config.json, resolving file:// URIs. */
function loadPackageConfig() {
    if (!fs.existsSync(PKG_CONFIG)) {
        console.error(`ERROR: ${PKG_CONFIG} not found. Run "apm install" or "npm run setup" first.`);
        exit(1);
    }
    const config = JSON.parse(fs.readFileSync(PKG_CONFIG, "utf8"));
    return config.packages.map(pkg => ({
        name: pkg.name,
        root: pkg.rootUri.startsWith("file://")
            ? url.fileURLToPath(pkg.rootUri)
            : pkg.rootUri,
    }));
}

// ---- Build phase ----

function build(repoRoot, rosen) {
    console.log("\n--- npm run setup ---");
    execSync("npm run setup", { cwd: repoRoot, stdio: "inherit" });
    console.log("  OK  setup (generator + npm install + compile:all)");

    const buildOhos = rosen ? "compile:ohos:rosen" : "compile:ohos";
    console.log(`\n--- npm run ${buildOhos} ---`);
    execSync(`npm run ${buildOhos}`, { cwd: repoRoot, stdio: "inherit" });
    console.log(`  OK  ${buildOhos}`);
}

// ---- Pack phase ----

function pack(outDir) {
    if (fs.existsSync(outDir)) {
        fs.rmSync(outDir, { recursive: true, force: true });
        console.log("  cleaned existing output directory");
    }
    fs.mkdirSync(outDir, { recursive: true });

    // Packages to exclude (standalone apps, tests)
    const EXCLUDE = new Set([
        "arktsx.a2ui.browser",
        "arktsx.a2ui.demo",
        "arktsx.a2ui-pretty-card",
        "arktsx.chat",
        "arktsx.demo",
        "arktsx.demo-a2ui",
        "arktsx.demo-media",
        "arktsx.gaze",
        "arktsx.genuibench",
        "arktsx.media.demo",
        "arktsx.qa",
        "arktsx.ui.demo",
        "arktsx.ui.playground",
        "arktsx.ui.test.headless",
    ]);
    // Packages that must not appear in aliases and allowed only transitively
    const EXCLUDE_ALIASES = new Set([
    ])

    const packages = loadPackageConfig();
    const dirNames = [];
    const aliasNames = [];

    for (const { name, root } of packages) {
        if (name.endsWith(".test") || EXCLUDE.has(name)) {
            console.log(`  SKIP  ${name}  (excluded)`);
            continue;
        }
        if (!fs.existsSync(root)) {
            console.log(`  SKIP  ${name}  (${root} not found)`);
            continue;
        }
        const dirName = safeDirName(name);
        const dest = path.join(outDir, "packages", dirName);
        dirNames.push(dirName);
        if (!EXCLUDE_ALIASES.has(name)) {
            aliasNames.push(name);
        }
        fs.cpSync(root, dest, { recursive: true, force: true, filter: sdkFilter });
        console.log(`  COPY  ${name}  →  packages/${dirName}`);

        // Normalize arkts.yml
        const ymlPath = path.join(dest, "arkts.yml");
        if (fs.existsSync(ymlPath)) {
            normalizeArktsYml(ymlPath);
            console.log(`  PATCH packages/${dirName}/arkts.yml`);
        }
    }

    // Copy platform/tool directories to arktsx/
    const EXTRA_DIRS = ["ohos", "ios", "scripts", "tools", "sdk"];
    for (const dir of EXTRA_DIRS) {
        const src = path.join(ROOT, dir);
        const dest = path.join(outDir, "arktsx", dir);
        if (!fs.existsSync(src)) {
            console.log(`  SKIP  ${dir}  (not found)`);
            continue;
        }
        fs.mkdirSync(path.join(outDir, "arktsx"), { recursive: true });
        fs.cpSync(src, dest, { recursive: true, force: true, filter: sdkFilter });
        console.log(`  COPY  ${dir}  →  arktsx/${dir}`);
    }

    // Rewrite .ohconf.json to use home-directory paths for SDK/CLT
    const ohConfOut = path.join(outDir, "arktsx", "tools", "ohos", ".ohconf.json");
    if (rewriteOhConf(ohConfOut)) {
        console.log(`  PATCH arktsx/tools/ohos/.ohconf.json  (paths → ~/OpenHarmony)`);
    }

    // todo: Create short-name symlinks for native module builds (CMake uses graphics/libc etc.)
    const SHORT_LINKS = [
        ["graphics", "arktsx.graphics"],
        ["libc", "arktsx.libc"],
        ["curl", "arktsx.curl"],
        ["audio", "arktsx.audio"],
        ["sqlite", "arktsx.sqlite"],
        ["haptics", "arktsx.haptics"],
        ["camera", "arktsx.camera"],
        ["device", "arktsx.device"],
        ["webview", "arktsx.webview"],
        ["framework", "arktsx.ui"]
    ];
    for (const [short, target] of SHORT_LINKS) {
        const packagesLinkPath = path.join(outDir, "packages", short);
        const packagesTargetPath = path.join(outDir, "packages", target);
        fs.symlinkSync(target, packagesLinkPath, "dir");
        console.log(`  LINK  packages/${short} → packages/${target}`);
        
        const arktsxLinkPath = path.join(outDir, "arktsx", short);
        const arktsxTargetPath = path.join(outDir, "../packages", target);
        fs.symlinkSync(path.join("..", "packages", target), arktsxLinkPath, "dir");
        console.log(`  LINK  arktsx/${short} → packages/${target}`);
    }

    // Copy the SDK bin/ proxies (android-bundle-resources, arkts, arkui3)
    // to the dist root so the `arkts.android.app` Gradle plugin can resolve
    // them via `<SDK_ROOT>/bin/...` and so the bin/ scripts can locate their
    // targets via dirname. Unix scripts (.sh / no extension) must keep exec bit.
    const binSrc = path.join(__dirname, "bin");
    const binDest = path.join(outDir, "bin");
    if (fs.existsSync(binSrc)) {
        fs.cpSync(binSrc, binDest, { recursive: true, force: true });
        for (const entry of fs.readdirSync(binDest)) {
            if (!entry.endsWith(".bat")) fs.chmodSync(path.join(binDest, entry), 0o755);
        }
        console.log(`  COPY  bin/  →  ${binDest}`);
    } else {
        console.log("  SKIP  bin/  (source not found)");
    }

    // Ship `pack --sfx` support. The CLI locates the packer via
    // <SDK_ROOT>/scripts/pack.mjs (resolveSdkRoot walks up from the CLI), and
    // the SFX step needs the arkui3-sfx launcher stub — copy both when they
    // exist so installed SDKs can pack without the source checkout or cargo.
    const packScriptsDest = path.join(outDir, "scripts");
    for (const f of ["pack.mjs", "oss-notices.mjs"]) {
        const src = path.join(REPO_ROOT, "scripts", f);
        if (fs.existsSync(src)) {
            fs.mkdirSync(packScriptsDest, { recursive: true });
            fs.copyFileSync(src, path.join(packScriptsDest, f));
            console.log(`  COPY  scripts/${f}  →  ${packScriptsDest}`);
        } else {
            console.log(`  SKIP  scripts/${f}  (not found)`);
        }
    }
    const sfxBinDest = path.join(outDir, "bin");
    const rustTarget = process.arch === "arm64" ? "aarch64-unknown-linux-gnu" : "x86_64-unknown-linux-gnu";
    const launcherCandidates = [
        path.join(__dirname, "launcher", "target", rustTarget, "release", "arkui3-sfx"),
        path.join(__dirname, "launcher", "target", "release", "arkui3-sfx"),
    ];
    const launcherSrc = launcherCandidates.find(p => fs.existsSync(p));
    if (launcherSrc) {
        fs.mkdirSync(sfxBinDest, { recursive: true });
        fs.copyFileSync(launcherSrc, path.join(sfxBinDest, "arkui3-sfx"));
        fs.chmodSync(path.join(sfxBinDest, "arkui3-sfx"), 0o755);
        console.log(`  COPY  arkui3-sfx  →  ${sfxBinDest}/arkui3-sfx`);
    } else {
        console.log("  SKIP  arkui3-sfx launcher  (cargo build arktsx/sdk/launcher to enable --sfx)");
    }

    // Copy the android-plugin source tree to <SDK_ROOT>/android-plugin
    const androidPluginSrc = path.join(__dirname, "android-plugin");
    const androidPluginDest = path.join(outDir, "android-plugin");
    if (fs.existsSync(androidPluginSrc)) {
        fs.cpSync(androidPluginSrc, androidPluginDest, { recursive: true, force: true, filter: sdkFilter });
        const pluginGradlew = path.join(androidPluginDest, "gradlew");
        if (fs.existsSync(pluginGradlew)) fs.chmodSync(pluginGradlew, 0o755);
        console.log(`  COPY  android-plugin/  →  ${androidPluginDest}`);
    } else {
        console.log("  SKIP  android-plugin/  (source not found)");
    }

    // Copy third-party dependencies (e.g. dr_mp3, miniaudio for native builds)
    if (fs.existsSync(path.join(ROOT, "..", "third-party"))) {
        fs.cpSync(path.join(ROOT, "..", "third-party"), path.join(outDir, "third-party"), { recursive: true, force: true, filter: sdkFilter });
        console.log(`  COPY  third-party  →  ${path.join(outDir, "third-party")}`);
    } else {
        console.log("  SKIP  third-party  (not found)");
    }

    // Copy node_modules dependencies (panda sdk, etc.)
    const NODE_MODULES_DEPS = [
        { src: "../../node_modules/@panda/sdk",         dest: "node_modules/@panda/sdk",
          subdirs: ["linux_host_tools", "ohos_arm64", "ets"] },
        { src: "../../node_modules/@panda/sdk-android", dest: "node_modules/@panda/sdk-android" },
        { src: "../../node_modules/@idlizer/ui2abc",    dest: "node_modules/@idlizer/ui2abc" },
        { src: "../../node_modules/@koalaui",           dest: "node_modules/@koalaui" },
        { src: "./ohos-plugin",                         dest: "node_modules/@arkts/ohos-plugin" },
        { src: "../../grasp/cli",                       dest: "node_modules/@arktsx/grasp" },
        { src: "../../grasp/server",                    dest: "node_modules/koala-grasp" },
        // device's meson.build resolves this at configure time for a
        // header-only JNI bridge; the dev repo gets it from the workspace
        // symlink, the dist has to carry it.
        { src: "../utils",                              dest: "node_modules/@arktsx/utils" },
    ];
    // The darwin panda toolchain (~340 MB: macOS host tools + iOS targets + a
    // 212 MB ArkTS plugin header tree) is only used by a macOS-host SDK. Skip it
    // on Linux so the redist stays under GitLab's artifact upload limit.
    if (process.platform === "darwin") {
        NODE_MODULES_DEPS.splice(2, 0, {
            src: "../../node_modules/@panda/sdk-darwin",
            dest: "node_modules/@panda/sdk-darwin",
        });
    }
    for (const dep of NODE_MODULES_DEPS) {
        const src = path.resolve(__dirname, dep.src);
        const dest = path.join(outDir, dep.dest);
        if (!fs.existsSync(src)) {
            console.log(`  SKIP  ${dep.src}  (not found)`);
            continue;
        }
        fs.mkdirSync(path.dirname(dest), { recursive: true });
        if (dep.subdirs) {
            // Copy only specified subdirectories, not the whole package
            for (const subdir of dep.subdirs) {
                const subSrc = path.join(src, subdir);
                const subDest = path.join(dest, subdir);
                if (!fs.existsSync(subSrc)) {
                    console.log(`  SKIP  ${dep.src}/${subdir}  (not found)`);
                    continue;
                }
                fs.cpSync(subSrc, subDest, { recursive: true, force: true, filter: sdkFilter });
                console.log(`  COPY  ${dep.src}/${subdir}  →  ${dest}`);
            }
        } else {
            fs.cpSync(src, dest, { recursive: true, force: true, filter: sdkFilter });
            console.log(`  COPY  ${dep.src}  →  ${dest}`);
        }
    }

    // Generate packages/aliases.json
    fs.writeFileSync(
        path.join(outDir, "packages", "aliases.json"),
        JSON.stringify({ arkui3: aliasNames }, null, 2) + "\n",
    );
    console.log(`  GEN   packages/aliases.json`);

    // Stage the repo LICENSE + THIRD-PARTY-NOTICES at the SDK root so
    // consumers receive the license terms of every embedded component.
    fs.copyFileSync(path.join(REPO_ROOT, "LICENSE"), path.join(outDir, "LICENSE"));
    stageOssNotices({ artifact: "arkui3-sdk", stageDir: outDir, rootDir: REPO_ROOT });

    console.log(`\nDone — SDK distribution written to ${outDir}`);
}

// ---- Archive phase ----

function archive(outDir, archiveFile) {
    console.log(`\n--- Creating archive: ${archiveFile} ---`);
    execSync(`cd "${outDir}" && zip -r "${archiveFile}" .`, { stdio: "inherit" });
    console.log(`  OK  archive created: ${archiveFile}`);
}

// ---- Publish phase ----

function publish(zipFile, force) {
    if (!fs.existsSync(zipFile)) {
        console.error(`ERROR: archive not found: ${zipFile}`);
        exit(1);
    }

    const username = process.env.OPENLAB_USERNAME;
    const password = process.env.OPENLAB_PASSWORD;
    if (!username || !password) {
        console.error("ERROR: OPENLAB_USERNAME and OPENLAB_PASSWORD env vars are required for --publish");
        exit(1);
    }

    const version = readSdkPkg().version;
    const baseUrl = "https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk";
    const publishUrl = `${baseUrl}/arkui3-sdk/${version}/${path.basename(zipFile)}`;
    const latestUrl = `${baseUrl}/arkui3-sdk/latest.version`;
    const sizeMB = (fs.statSync(zipFile).size / (1024 * 1024)).toFixed(1);

    // Check if this version already exists
    if (!force) {
        try {
            execSync(
                `curl -sS --fail -k -I -u "${username}:${password}" "${publishUrl}"`,
                { stdio: "pipe" }
            );
            console.error(`ERROR: version ${version} already exists on nexus. Use --force-publish to overwrite.`);
            exit(1);
        } catch {
            // 404 or error = does not exist, proceed
        }
    }

    console.log(`\n--- Publishing ${path.basename(zipFile)} (${sizeMB} MB) to ${publishUrl} ---`);
    execSync(
        `curl -sS --fail -k -u "${username}:${password}" -X PUT --upload-file "${zipFile}" -H "Content-Type: application/zip" "${publishUrl}"`,
        { stdio: "inherit" }
    );
    console.log(`  OK  published to ${publishUrl}`);

    // Checksum next to the zip so install.sh can verify downloads end-to-end
    const hash = createHash("sha256");
    const fd = fs.openSync(zipFile, "r");
    const chunk = Buffer.alloc(1024 * 1024);
    let bytesRead;
    while ((bytesRead = fs.readSync(fd, chunk, 0, chunk.length, null)) > 0) {
        hash.update(chunk.subarray(0, bytesRead));
    }
    fs.closeSync(fd);
    const shaFile = `${zipFile}.sha256`;
    fs.writeFileSync(shaFile, hash.digest("hex") + "\n");
    execSync(
        `curl -sS --fail -k -u "${username}:${password}" -X PUT --upload-file "${shaFile}" -H "Content-Type: text/plain" "${publishUrl}.sha256"`,
        { stdio: "inherit" }
    );
    console.log(`  OK  checksum published to ${publishUrl}.sha256`);
    fs.unlinkSync(shaFile);

    // Upload latest.version
    const enc = Buffer.from(`${username}:${password}`).toString("base64");
    const auth = `Basic ${enc}`;
    const versionFile = path.join(path.dirname(zipFile), "latest.version");
    fs.writeFileSync(versionFile, version + "\n");
    console.log(`\n--- Uploading latest.version (${version}) to ${latestUrl} ---`);
    execSync(
        `curl -sS --fail -k -H "Authorization: ${auth}" --upload-file "${versionFile}" "${latestUrl}"`,
        { stdio: "inherit" }
    );
    console.log(`  OK  latest.version uploaded`);
    fs.unlinkSync(versionFile);

    // Versionless bootstrap assets: install.sh resolves latest.version itself,
    // start.html is the QR landing page. Published at the repo root (short URL)
    // and at the legacy /arkui3-sdk/ inner path (both stay valid forever).
    for (const [asset, type] of [["install.sh", "text/plain"], ["start.html", "text/html"]]) {
        const assetPath = path.join(__dirname, asset);
        if (!fs.existsSync(assetPath)) {
            console.warn(`  WARN  ${asset} not found at ${assetPath}, skipping`);
            continue;
        }
        for (const assetUrl of [`${baseUrl}/${asset}`, `${baseUrl}/arkui3-sdk/${asset}`]) {
            console.log(`\n--- Uploading ${asset} to ${assetUrl} ---`);
            execSync(
                `curl -sS --fail -k -H "Authorization: ${auth}" -X PUT --upload-file "${assetPath}" -H "Content-Type: ${type}" "${assetUrl}"`,
                { stdio: "inherit" }
            );
            console.log(`  OK  ${asset} uploaded`);
        }
    }
}

// ---- CLI ----

const SDK_PKG_ROOT = path.join(__dirname, "cli");

function readSdkPkg() {
  return JSON.parse(fs.readFileSync(path.join(SDK_PKG_ROOT, "package.json"), "utf8"))
}

function nextSdkVersion() {
  const [major, minor, patch] = readSdkPkg().version.split(".").map(Number)
  return `${major}.${minor}.${patch + 1}`
}

function bumpSdkVersionInPlace() {
  const pkgPath = path.join(SDK_PKG_ROOT, "package.json")
  let raw = fs.readFileSync(pkgPath, "utf8")
  const match = raw.match(/^(\s*)"version"\s*:\s*"([^"]+)"/m)
  if (!match) throw new Error("Version field not found in cli/package.json")
  const [full, indent] = match
  const next = nextSdkVersion()
  raw = raw.replace(full, `${indent}"version": "${next}"`)
  fs.writeFileSync(pkgPath, raw)
}

function doBumpSdkVersion() {
  const from = readSdkPkg().version
  const to = nextSdkVersion()
  let lastVer
  try {
    const repoRoot = execSync("git rev-parse --show-toplevel", { cwd: SDK_PKG_ROOT, encoding: "utf8" }).trim()
    const relPath = path.relative(repoRoot, path.join(SDK_PKG_ROOT, "package.json"))
    const raw = execSync(`git show HEAD:${relPath}`, { cwd: SDK_PKG_ROOT, encoding: "utf8" })
    lastVer = JSON.parse(raw).version
  } catch {
    lastVer = from
  }
  if (from !== lastVer) {
    console.log(`SDK version already bumped: ${lastVer} → ${from}`)
    return
  }
  bumpSdkVersionInPlace()
  console.log(`SDK version bumped: ${from} → ${to}`)
}

const { values: cliOptions } = parseArgs({
    options: {
        help: { type: 'boolean', short: 'h' },
        out: { type: 'string', short: 'o' },
        "skip-build": { type: 'boolean' },
        "skip-assemble": { type: 'boolean' },
        "skip-archive": { type: 'boolean' },
        archive: { type: 'string', short: 'a' },
        publish: { type: 'boolean', short: 'p' },
        "bump-version": { type: 'boolean', short: 'v' },
        rosen: { type: 'boolean' },
        "force-publish": { type: 'boolean' },
    },
});

if (cliOptions.help) {
    usage();
    exit(0);
}

/** Return the platform-specific SDK directory name. */
function defaultSdkDirName() {
    const os = process.platform === "darwin" ? "macos" : "linux";
    const arch = process.arch === "x64" ? "x64" : "arm64";
    return `arkui3-sdk-${os}-${arch}`;
}

const outDir = path.resolve(cliOptions.out || path.join(REPO_ROOT, defaultSdkDirName()));
const archiveFile = path.resolve(cliOptions.archive || outDir + ".zip");

const standAlone = !cliOptions["skip-build"] && !cliOptions["skip-assemble"] && !cliOptions["skip-archive"] && !cliOptions["publish"]

if (cliOptions["bump-version"]) {
    doBumpSdkVersion()
    if (standAlone) exit(0)
}

console.log(`Output directory: ${outDir}`);

if (!cliOptions["skip-build"]) {
    build(REPO_ROOT, cliOptions.rosen);
    console.log("");
}

if (!cliOptions["skip-assemble"]) {
    pack(outDir);
}

if (!cliOptions["skip-archive"]) {
    archive(outDir, archiveFile);
}

if (cliOptions.publish || cliOptions["force-publish"]) {
    publish(archiveFile, !!cliOptions["force-publish"]);
}

function usage() {
    console.log(`USAGE: node sdk.mjs [OPTION]...

Assembles SDK packages and dependencies into a single distribution directory.

Before assembling, runs:
- npm run setup              # generator + deps + compile:all
- npm run compile:ohos         # native modules + arktsxcomponent (skia)
- npm run compile:ohos:rosen   # native modules + arktsxcomponent (rosen) -- with ohos-rosen target
The output directory is then archived (unless --skip-archive is passed).

OPTIONS:
    -h, --help              show this help and exit
    -o, --out=PATH          output directory (default: sdk-dist)
    -a, --archive=NAME      archive file path (default: <out>.zip)
    --skip-build            skip compilation
    --rosen                 build OHOS native modules with the Rosen graphics backend
    --skip-assemble         skip assembling
    --skip-archive          skip archiving
    -p, --publish           publish archive
    --force-publish         publish, overwriting existing version on nexus
    -v, --bump-version      bump SDK version (cli/package.json)
`);
}
