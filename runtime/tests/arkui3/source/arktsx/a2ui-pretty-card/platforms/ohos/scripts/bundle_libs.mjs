/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
 * Bundles the self-contained native set into this module's HAR.
 *
 * This package ships as a STANDALONE `.har` — consumed by an arbitrary OHOS app
 * through a single `file:` dependency — not as a package inside the arkui3 SDK.
 * A consumer's HAP therefore flattens only this HAR's own `libs/`/`rawfile/` plus
 * its vendored deps — it does not inherit the SDK's native-module set, so the
 * guest Panda VM's full runtime must be bundled here explicitly (see
 * [[OHOS_Device_Debugging]] for the HAR-no-flattening rule).
 *
 * This script copies the guest's `.so` explicitly; the `.abc` (etsstdlib + the
 * app bytecode) land in rawfile/ via stage 1 and `arkui3 build -p ohos -t har`.
 *
 * Three stages:
 *   1. Reuse arktsxcomponent's `bundle_libs.mjs` with `--target <this module>`
 *      to vendor the Panda VM runtime `.so` set and `etsstdlib.abc`.
 *   2. Bundle the per-package native modules from every package's
 *      `prebuilts/ohos-arm64/`, minus `NATIVE_MODULE_EXCLUDE` (graphics + cv).
 *      The framework glue and the Panda runtime ride in with the axcomp har
 *      (stage 3).
 *   3. Copy the built arktsxcomponent.har into `hars/`. The oh-package.json5
 *      dependency `file:./hars/arktsxcomponent.har` then ships inside this
 *      HAR, so any external consumer's ohpm resolves it from the extracted
 *      package tree — the only `file:` form that survives HAR distribution
 *      (a path outside the package never resolves at the consumer side).
 */

import fs from "fs"
import path from "path"
import { spawnSync } from "child_process"

const __dirname = path.dirname(new URL(import.meta.url).pathname)
const MODULE_DIR = path.resolve(__dirname, "..")
const ARKTSX_DIR = path.resolve(MODULE_DIR, "..", "..", "..")
const FRAMEWORK_OHOS = path.join(ARKTSX_DIR, "framework", "platforms", "ohos")
const ARKUI3_SO_DEST = path.join(MODULE_DIR, "libs", "arm64-v8a")

const NATIVE_MODULE_EXCLUDE = [
    "libGraphicsNativeModule.so",  // rides in with the vendored arktsxcomponent har
    "libCvNativeModule.so",        // not used
]

function runFrameworkBundleLibs() {
    // Reuse the framework bundler via --target rather than hardcode the list: the
    // Panda runtime `.so` set + etsstdlib.abc are defined in the framework
    // (PANDA_RUNTIME_CORE_DIR + ABC_LIBS) and drift with the Panda SDK.
    const script = path.join(FRAMEWORK_OHOS, "scripts", "bundle_libs.mjs")
    const res = spawnSync(
        process.execPath, [script, "--bundle-libs", "--target", MODULE_DIR],
        { stdio: "inherit" },
    )
    if (res.status !== 0) {
        throw new Error(`arktsxcomponent bundle_libs.mjs exited ${res.status}`)
    }
}

function bundleNativeModules() {
    fs.mkdirSync(ARKUI3_SO_DEST, { recursive: true })
    // Every native package builds its OHOS module through build-native.mjs into
    // prebuilts/ohos-arm64/ (the path its hook/build.yml declares), so the
    // frame runtime and this guest HAR both read from one place.
    for (const pkg of fs.readdirSync(ARKTSX_DIR)) {
        const pkgPrebuiltsDir = path.join(ARKTSX_DIR, pkg, "prebuilts", "ohos-arm64")
        if (!fs.existsSync(pkgPrebuiltsDir)) continue
        for (const f of fs.readdirSync(pkgPrebuiltsDir).filter((f) => f.endsWith(".so"))) {
            if (NATIVE_MODULE_EXCLUDE.includes(f)) continue
            fs.copyFileSync(path.join(pkgPrebuiltsDir, f), path.join(ARKUI3_SO_DEST, f))
        }
    }
}

function bundleArktsXComponentHar() {
    const src = path.join(FRAMEWORK_OHOS, "build", "default", "outputs", "default", "arktsxcomponent.har")
    if (!fs.existsSync(src)) {
        throw new Error(`arktsxcomponent.har not found: ${src} (run build:arktsxcomponent first)`)
    }
    fs.mkdirSync(path.join(MODULE_DIR, "hars"), { recursive: true })
    fs.copyFileSync(src, path.join(MODULE_DIR, "hars", "arktsxcomponent.har"))
}

function main() {
    // Clear the dest first: a package removed from the native set would otherwise leave a stale .so behind.
    fs.rmSync(ARKUI3_SO_DEST, { recursive: true, force: true })

    runFrameworkBundleLibs()
    bundleNativeModules()
    bundleArktsXComponentHar()

    const soCount = fs.readdirSync(ARKUI3_SO_DEST).filter((f) => f.endsWith(".so")).length
    console.log(`  bundled ${soCount} .so file(s) -> libs/arm64-v8a/ (panda runtime + native modules)`)
    console.log(`  bundled arktsxcomponent.har -> hars/ (self-contained HAR dependency)`)
}

main()
