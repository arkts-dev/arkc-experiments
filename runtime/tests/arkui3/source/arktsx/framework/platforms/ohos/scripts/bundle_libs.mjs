/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

/**
 * Bundles Panda VM runtime .so libraries and .abc bytecode libraries into the
 * HAR before the hvigor build. ArkUI3 native-module .so libraries are built per
 * package by `npm run compile:native:ohos-arm64` into prebuilts/ohos-arm64/;
 * each app's `arkui3 build -p ohos` stages the hook-declared assets into its
 * entry libs.
 *
 * --bundle-libs         Copy Panda .so files to libs/arm64-v8a/ and .abc files to rawfile/
 *
 * AOT compilation is an app-build step: `arkui3 build -p ohos --aot` AOT-compiles
 * etsstdlib.abc and the app .abc into .an.so files under the app's entry/libs/arm64-v8a/.
 */

import { program } from 'commander'
import { fileURLToPath } from 'url'
import path from 'path'
import fs from 'fs'
import { info, log, error } from './log.mjs'
import { init as initOhRun, runHdc } from '../../../../tools/ohos/cli/run.mjs'

const __dirname = path.dirname(fileURLToPath(import.meta.url))

initOhRun({ projectRoot: path.join(__dirname, '..', 'har-builder') })

const ROOT = path.resolve(__dirname, '../../../../..')
const ARKTSX_DIR = path.resolve(ROOT, 'arktsx')
const DEVICE_ABC_LIBS_DIR = "/system/framework"
// Bundle destinations default to this (framework) package's own libs/rawfile.
// `--target <platforms/ohos-dir>` redirects to another module (e.g.
// a2ui-pretty-card), so a self-contained consumer HAR can reuse this bundler
// instead of duplicating it.
const DEFAULT_TARGET_DIR = path.resolve(ARKTSX_DIR, 'framework', 'platforms', 'ohos')
const soLibsDirFor = (targetDir) => path.join(targetDir, 'libs', 'arm64-v8a')
const abcLibsDirFor = (targetDir) => path.join(targetDir, 'src', 'main', 'resources', 'rawfile')
// Two standalone build layouts are supported:
//   ARK_STANDALONE_GN_BUILD   — GN layout (out/arm64.release/...)
//   ARK_STANDALONE_CMAKE_BUILD — CMake layout (out_arm64/...)
// At most one should be set; if both are set, GN wins (preserves prior behavior).
const ARK_STANDALONE_GN_BUILD = process.env.ARK_STANDALONE_GN_BUILD
const ARK_STANDALONE_CMAKE_BUILD = process.env.ARK_STANDALONE_CMAKE_BUILD
const ARK_STANDALONE_BUILD = ARK_STANDALONE_GN_BUILD || ARK_STANDALONE_CMAKE_BUILD

const PANDA_RUNTIME_CORE_DIR = !ARK_STANDALONE_BUILD
    ? path.join(ROOT, "node_modules/@panda/sdk/ohos_arm64/lib")
    : ARK_STANDALONE_GN_BUILD
        ? path.join(ARK_STANDALONE_GN_BUILD, 'out/arm64.release/arkcompiler/runtime_core')
        : path.join(ARK_STANDALONE_CMAKE_BUILD, 'out_arm64/sdk/ohos_arm64/lib')

const DEVICE_BOOTPATH_JSON = path.join(DEVICE_ABC_LIBS_DIR, 'bootpath.json')
const ORIG_BOOTPATH_JSON = path.join(__dirname, '..', 'bootpath.orig.json')
const UPDATED_BOOTPATH_JSON = path.join(__dirname, '..', 'bootpath.updated.json')

// External .so deps not present in PANDA_RUNTIME_CORE_DIR.
// - GN build: zlib + ICU (.so, not the .z.so variant) + libc++.so live under
//   out/arm64.release/thirdparty/ and prebuilts/.
// - cmake build: ICU .z.so are already in out_arm64/lib/ (bundled via the
//   readdirSync glob in bundlePandaLibs), zlib is statically linked into
//   libarkbase; the only external dep is libc++_shared.so from the OHOS SDK.
// - @panda/sdk fallback: deps empty (sdk is self-contained).
const OHOS_SDK_NATIVE = process.env.OHOS_SDK_NATIVE
const PANDA_SO_DEPS = !ARK_STANDALONE_BUILD ? [] : ARK_STANDALONE_GN_BUILD ? [
    path.join(ARK_STANDALONE_GN_BUILD, 'out/arm64.release/thirdparty/zlib/libshared_libz.so'),
    path.join(ARK_STANDALONE_GN_BUILD, 'out/arm64.release/thirdparty/icu/libhmicui18n.so'),
    path.join(ARK_STANDALONE_GN_BUILD, 'out/arm64.release/thirdparty/icu/libhmicuuc.so'),
    path.join(ARK_STANDALONE_GN_BUILD, 'prebuilts/clang/ohos/linux-x86_64/llvm/lib/aarch64-linux-ohos/libc++.so'),
] : [
    path.join(OHOS_SDK_NATIVE, 'llvm/lib/aarch64-linux-ohos/libc++_shared.so'),
]

let ABC_LIBS = undefined

function setAbcLibs() {
    ABC_LIBS = new Map()
    if (ARK_STANDALONE_GN_BUILD) {
        ABC_LIBS.set(path.join(ARK_STANDALONE_GN_BUILD, 'out/arm64.release/gen/arkcompiler/runtime_core/static_core/plugins/ets/etsstdlib.abc'), 'etsstdlib.abc')
    } else if (ARK_STANDALONE_CMAKE_BUILD) {
        ABC_LIBS.set(path.join(ARK_STANDALONE_CMAKE_BUILD, 'out_arm64/sdk/ets/etsstdlib.abc'), 'etsstdlib.abc')
    } else {
        ABC_LIBS.set(path.join(ROOT, 'node_modules/@panda/sdk/ets/etsstdlib.abc'), 'etsstdlib.abc')
    }
}

function sanityCheckBootpath(bootpathJson) {
    const config = JSON.parse(fs.readFileSync(bootpathJson, 'utf8'))
    const testLib = path.join(DEVICE_ABC_LIBS_DIR, 'arkui3.abc')
    if (config.bootpath && config.bootpath.includes(testLib)) {
        error(`Error: bootpath.json already contains '${testLib}', likely it has already been pushed to device`)
        process.exit(1)
    }
}

function updateBootpath() {
    log("Pulling bootpath.json from device...")
    runHdc(`file recv "${DEVICE_BOOTPATH_JSON}" "${ORIG_BOOTPATH_JSON}.tmp"`)
    sanityCheckBootpath(`${ORIG_BOOTPATH_JSON}.tmp`)
    fs.renameSync(`${ORIG_BOOTPATH_JSON}.tmp`, ORIG_BOOTPATH_JSON, { overwrite: true })
    log(`Original bootpath.json is saved to ${ORIG_BOOTPATH_JSON}`)

    let config = { bootpath: "" }

    const data = fs.readFileSync(ORIG_BOOTPATH_JSON, 'utf8')
    config = JSON.parse(data)
    
    const origLibs = config.bootpath.split(':')
    const newLibs = ABC_LIBS.map(([_, libName])  => path.join(DEVICE_ABC_LIBS_DIR, libName))
    const updatedLibs = [...new Set([...origLibs, ...newLibs])]

    config.bootpath = updatedLibs.join(':')

    fs.writeFileSync(UPDATED_BOOTPATH_JSON, JSON.stringify(config, null, 2))
    log(`Updated bootpath.json is saved to ${UPDATED_BOOTPATH_JSON}`)
}

function ensureFileOrDirExists(fileOrDir) {
    if (!fs.existsSync(fileOrDir)) {
        error(`Error: missing ${fileOrDir}`)
        throw new Error(`Missing ${fileOrDir}`)
    }
}

function pushAbcLibs() {
    if (!fs.existsSync(UPDATED_BOOTPATH_JSON)) {
        error(`Error: '${UPDATED_BOOTPATH_JSON}' not found`)
        error("Run with '--update-bootpath' options first")
        process.exit(1)
    }
    info(`Pushing .abc libs to ${DEVICE_ABC_LIBS_DIR}`)
    ABC_LIBS.forEach((libDstName, libSrcPath)  => {
        ensureFileOrDirExists(libSrcPath)
        log(path.join(DEVICE_ABC_LIBS_DIR, libDstName))
        runHdc(`file send "${libSrcPath}" "${DEVICE_ABC_LIBS_DIR}/${libDstName}"`)
    })
    info("Pushing bootpath.json")
    runHdc(`file send "${UPDATED_BOOTPATH_JSON}" "${DEVICE_BOOTPATH_JSON}"`)
}

function bundleSoLibs(targetDir) {
    const BUNDLE_SO_LIBS_DIR = soLibsDirFor(targetDir)
    const copyFile = (srcFile) => {
        ensureFileOrDirExists(srcFile)
        log(`  ${path.relative(ROOT, srcFile)}`)
        const dstFile = path.join(BUNDLE_SO_LIBS_DIR, path.basename(srcFile))
        fs.copyFileSync(srcFile, dstFile)
    }
    if (!fs.existsSync(BUNDLE_SO_LIBS_DIR)) {
        fs.mkdirSync(BUNDLE_SO_LIBS_DIR, { recursive: true })
    }

    info(`Bundling Panda VM .so libs to ${path.relative(ROOT, BUNDLE_SO_LIBS_DIR)}`)
    ensureFileOrDirExists(PANDA_RUNTIME_CORE_DIR)
    fs.readdirSync(PANDA_RUNTIME_CORE_DIR)
        .filter(f => f.endsWith('.so'))
        .forEach(f => copyFile(path.join(PANDA_RUNTIME_CORE_DIR, f)))
    PANDA_SO_DEPS.forEach(lib => copyFile(lib))
}

function bundleAbcLibs(targetDir) {
    const BUNDLE_ABC_LIBS_DIR = abcLibsDirFor(targetDir)
    info(`Bundling .abc libs to ${path.relative(ROOT, BUNDLE_ABC_LIBS_DIR)}`)
    if (!fs.existsSync(BUNDLE_ABC_LIBS_DIR)) {
        fs.mkdirSync(BUNDLE_ABC_LIBS_DIR, { recursive: true })
    }
    ABC_LIBS.forEach((libDstName, libSrcPath) => {
        ensureFileOrDirExists(libSrcPath)
        log(`  ${path.relative(ROOT, libSrcPath)}`)
        fs.copyFileSync(libSrcPath, path.join(BUNDLE_ABC_LIBS_DIR, libDstName))
    })
}

program
    .description('Pushing .abc libs to device')
    .option('-b, --bundle-libs', 'bundle .abc and .so libraries into the hap file')
    .option('-t, --target <dir>', 'bundle into <dir> (a platforms/ohos module dir) instead of this package')
    // legacy options for running with the stock Panda VM on the device
    // .option('-u, --update-bootpath', 'sync and update bootpath.json')
    // .option('-p, --push-libs', 'push .abc libraries to device')
    .action((options) => {
        if (!Object.keys(options).length) {
            program.help()
            return
        }
        setAbcLibs()
        if (options.bundleLibs) {
            const targetDir = options.target ? path.resolve(options.target) : DEFAULT_TARGET_DIR
            bundleAbcLibs(targetDir)
            bundleSoLibs(targetDir)
            return
        }
        if (options.updateBootpath) {
            updateBootpath()
            return
        }
        if (options.pushLibs) {
            pushAbcLibs()
            info("Rebooting...")
            runHdc('shell reboot')
            return
        }
    })

program.parse()
