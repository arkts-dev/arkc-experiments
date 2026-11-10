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

import path from "path"
import fs from "fs"
import os from "os"
import chalk from "chalk"
import { ohConfDefault, DEFAULT_SDK_PATH, DEFAULT_TOOLS_PATH, detectToolsVersion } from "./ohconf.mjs"
import { copyDirSync, isEmptyDir, moveDirSync, parseJsonSync } from "../../utils/filesystem/files.mjs"
import { Message } from "../../utils/log/message.mjs"
import { platformName } from "../../utils/system.mjs"
import { compareVersions } from "../../utils/versions.mjs"

/**
 * OpenHarmony SDK component.
 */
export const OH_SDK_COMPONENT = {
    ets: "ets",
    js: "js",
    native: "native",
    toolchains: "toolchains",
    previewer: "previewer"
}

const OH_UNI_PACKAGE_NAME = "oh-uni-package.json"

/**
 * Read the API version from an SDK directory's ets/oh-uni-package.json.
 * @param sdkDir — a path to the SDK version directory (e.g. ~/OpenHarmony/sdk/20)
 * @returns API version string (e.g. "20", "26.0.0"), or undefined
 */
export function readApiVersion(sdkDir) {
    try {
        // If sdkDir is a root SDK path (contains version subdirectories),
        // resolve the version directory first.
        let versionDir = sdkDir
        if (!fs.existsSync(path.join(sdkDir, OH_SDK_COMPONENT.ets, OH_UNI_PACKAGE_NAME)) &&
            !fs.existsSync(path.join(sdkDir, "openharmony", OH_SDK_COMPONENT.ets, OH_UNI_PACKAGE_NAME))) {
            const found = ohSdkVersionDir(sdkDir, false)
            if (found) versionDir = path.join(sdkDir, found)
        }

        // Try ets/oh-uni-package.json inside the directory
        let uniPkgPath = path.join(versionDir, OH_SDK_COMPONENT.ets, OH_UNI_PACKAGE_NAME)
        if (!fs.existsSync(uniPkgPath)) {
            // Try openharmony/ets/oh-uni-package.json (legacy layout)
            uniPkgPath = path.join(versionDir, "openharmony", OH_SDK_COMPONENT.ets, OH_UNI_PACKAGE_NAME)
        }
        if (!fs.existsSync(uniPkgPath)) return undefined
        const uniPkg = parseJsonSync(uniPkgPath)
        return uniPkg.apiVersion ? String(uniPkg.apiVersion) : undefined
    } catch (_) {
        return undefined
    }
}

/**
 * Downloads OpenHarmony SDK.
 * @param options
 *      dstPath: path to download
 *      sdkVersion: SDK version, or default
 *      branchName: SDK branch name
 *      sdkComponent: optional SDK component to identify the SDK archive
 *      throwIfExists: True for rising an exception in case destination needs to be pre-removed
 *      logIfExists: logs if SDK already exists at the provided {@link dstPath}
 * @return False if SDK already exists, otherwise true (or exceptions)
 */
export async function downloadSdk(options) {
    const dstPath = options.dstPath       // root dir where SDKs are stored (e.g. ~/OpenHarmony/sdk)
    const sdkVersion = options.sdkVersion
    const branchName = options.branchName
    const sdkComponent = options.sdkComponent
    const throwIfExists = options.throwIfExists ?? true
    const logIfExists = options.logIfExists ?? true

    const sdkName = sdkComponent ? `SDK/${sdkComponent}` : "SDK"

    // Check if this SDK version already exists under any API-version subdirectory.
    if (fs.existsSync(dstPath)) {
        for (const name of fs.readdirSync(dstPath)) {
            if (name.includes('.backup')) continue
            const subDir = path.join(dstPath, name)
            if (!fs.lstatSync(subDir).isDirectory()) continue
            const existingVer = ohSdkVersion(path.join(subDir, OH_SDK_COMPONENT.ets), false)
            if (existingVer === sdkVersion) {
                if (logIfExists) {
                    Message.info(`OpenHarmony ${sdkName} ${chalk.yellowBright(sdkVersion)} is found at ${chalk.yellowBright(subDir)}`)
                }
                if (throwIfExists) {
                    throw new Error(`OpenHarmony ${sdkName} ${sdkVersion} is found at ${subDir}`);
                }
                return false
            }
        }
    }

    Message.info(`Downloading ${chalk.yellowBright(`OpenHarmony ${sdkName} ${sdkVersion}`)}...`)
    let packageName = "ohos-sdk"
    let fileName = ''
    if (sdkComponent) {
        packageName = "ohos-sdk-" + sdkComponent
        fileName = `${packageName}-${sdkVersion}.zip`;
    } else {
        fileName = `{package}-{version}-{branch}-{platform}`
            .replace("{package}", packageName)
            .replace("{version}", sdkVersion)
            .replace("{branch}", branchName)
            .replace("{platform}", platformName()) + ".zip"
    }

    // Extract to a temp directory so we can inspect content before moving.
    const tmpDir = path.join(os.tmpdir(), `ohos-sdk-${process.pid}-${Date.now()}`)
    fs.mkdirSync(tmpDir, { recursive: true })

    const download = async (packageVersion) => {
        const { Openlab } = await import("../../storage/openlab/openlab.mjs")
        const openlab = new Openlab()
        await openlab.downloadRawArchive(
            packageName,
            packageVersion,
            fileName,
            tmpDir,
            null,
            sdkComponent === OH_SDK_COMPONENT.ets
        )
    }
    try {
        const packageVersion = ohSdkVersionToPackageVersion(sdkVersion)
        await download(packageVersion)
    } catch (error) {
        if (error instanceof Error && error.message.includes("404")) {
            const packageVersion = ohSdkVersionToPackageVersion(sdkVersion, true)
            Message.info(`Try to download with old package name format ${chalk.yellowBright(packageVersion)}...`)
            await download(packageVersion)
        } else {
            fs.rmSync(tmpDir, { recursive: true, force: true })
            throw error
        }
    }

    // The extracted SDK always has a top-level directory named after the API version
    // (e.g. "20/ets/…" or "20.0.49/ets/…"). Find it.
    const tmpDirs = fs.readdirSync(tmpDir).filter(n => fs.lstatSync(path.join(tmpDir, n)).isDirectory())
    if (tmpDirs.length === 0) {
        Message.error(`No SDK directory found in extracted archive`)
        fs.rmSync(tmpDir, { recursive: true, force: true })
        throw new Error("SDK download failed: unexpected archive layout")
    }
    // The directory name from the zip IS the API version (e.g. "20" or "20.0.49").
    const apiVer = tmpDirs[0]
    const sdkDir = path.join(tmpDir, apiVer)
    const targetDir = path.join(dstPath, apiVer)

    // Clash check: an SDK with the same API version already exists.
    if (fs.existsSync(targetDir)) {
        const existingVer = ohSdkVersion(path.join(targetDir, OH_SDK_COMPONENT.ets), false)
        if (existingVer === sdkVersion) {
            if (logIfExists) {
                Message.info(`OpenHarmony ${sdkName} ${chalk.yellowBright(sdkVersion)} is found at ${chalk.yellowBright(targetDir)}`)
            }
            fs.rmSync(tmpDir, { recursive: true, force: true })
            if (throwIfExists) throw new Error(`OpenHarmony ${sdkName} ${sdkVersion} is found at ${targetDir}`);
            return false
        }
        // Same API, different SDK version — backup the existing one.
        let backupPath = path.join(dstPath, `${apiVer}.backup`)
        let n = 1
        while (fs.existsSync(backupPath)) backupPath = path.join(dstPath, `${apiVer}.backup.${n++}`)
        Message.info(`Backing up existing ${chalk.yellowBright(apiVer)} (${existingVer}) to ${chalk.yellowBright(backupPath)}...`)
        if (!moveDirSync(targetDir, backupPath)) {
            const msg = `Failed to backup '${targetDir}'! Please remove it manually.`
            Message.error(msg)
            fs.rmSync(tmpDir, { recursive: true, force: true })
            throw new Error(msg)
        }
    }

    Message.info(`Installing ${chalk.yellowBright(`OpenHarmony ${sdkName} ${sdkVersion}`)} to ${chalk.yellowBright(targetDir)}...`)
    fs.mkdirSync(path.dirname(targetDir), { recursive: true })
    if (!moveDirSync(sdkDir, targetDir)) {
        const msg = `Failed to move '${sdkDir}' to '${targetDir}'!`
        Message.error(msg)
        fs.rmSync(tmpDir, { recursive: true, force: true })
        throw new Error(msg)
    }
    // Clean up the now-empty temp directory.
    try { fs.rmdirSync(tmpDir) } catch (_) {}
    return true
}

/**
 * Downloads OpenHarmony SDK ETS API to {@link dstPath}.
 */
export async function downloadSdkEtsApi(dstPath, version) {
    if (fs.existsSync(dstPath)) {
        if (version !== ohSdkVersion(dstPath, false)) {
            try {
                fs.rmSync(dstPath, {recursive: true, force: true})
            } catch (e) {
                error(`Failed to remove '${dstPath}'! Please do it manually.`)
                return false
            }
        } else {
            Message.info(`OpenHarmony SDK API ${chalk.yellowBright(version)} is found at ${chalk.yellowBright(dstPath)}`)
            return
        }
    }
    const tmp = path.join(os.tmpdir(), `ohos-sdk-ets-${process.pid}-${Date.now()}`)

    try {
        Message.info(`Getting ZIP to ${chalk.yellowBright(tmp)}`)
        await downloadSdk({
            dstPath: tmp,
            sdkVersion: version,
            sdkComponent: OH_SDK_COMPONENT.ets,
            throwIfExists: false
        })
        // downloadSdk extracts to tmp/<apiVer>/ets/… — find the SDK directory.
        const tmpDirs = fs.readdirSync(tmp).filter(n => fs.lstatSync(path.join(tmp, n)).isDirectory())
        if (tmpDirs.length === 0) {
            error(`No SDK directory found after extraction`)
            return
        }
        const sdkDir = path.join(tmp, tmpDirs[0])
        const etsPath = path.join(sdkDir, OH_SDK_COMPONENT.ets)

        Message.info(`Copying OpenHarmony SDK API ${chalk.yellowBright(version)} to ${chalk.yellowBright(dstPath)}`)
        fs.mkdirSync(dstPath)
        const srcApi = path.join(etsPath, "api")
        const dstApi = path.join(dstPath, "api")
        if (copyDirSync(srcApi, dstApi, true)) {
            const ohUniPackagePath = path.join(etsPath, OH_UNI_PACKAGE_NAME)
            if (fs.existsSync(ohUniPackagePath)) {
                fs.copyFileSync(ohUniPackagePath, path.join(dstPath, OH_UNI_PACKAGE_NAME))
            }
        }
    } finally {
        fs.rmSync(tmp, { recursive: true, force: true })
    }
}

export async function downloadSdkPrebuiltEts(dstPath, version) {
    if (fs.existsSync(dstPath) && !isEmptyDir(dstPath)) return

    const packageVersion = version
    let packageName = "ohos-sdk-prebuilt"
    let fileName = `ets-${platformName()}-x64-${packageVersion}-Canary.zip`

    const { Openlab } = await import("../../storage/openlab/openlab.mjs")
    const openlab = new Openlab()
    await openlab.downloadRawArchive(
        packageName,
        packageVersion,
        fileName,
        dstPath,
        null
    )
}

/**
 * Returns OpenHarmony SDK info:
 * path: a path to the requested {@link OH_SDK_COMPONENT}
 * version: SDK version
 * legacy: whether the SDK version is legacy
 *
 * @see MAX_LEGACY_OHSDK_VERSION
 */
export function sdkInfo(sdkPath, sdkComponent = OH_SDK_COMPONENT.ets, failIfUnknown = true) {
    const openHarmonyNextNames = [
        "HarmonyOS-NEXT-DB1",
        "HarmonyOS-NEXT-DP1",
        "HarmonyOS-NEXT-DP2"
    ]
    openHarmonyNextNames.forEach(dirName => {
        const openHarmonyNextPath = path.join(sdkPath, dirName)
        if (fs.existsSync(openHarmonyNextPath)) {
            sdkPath = openHarmonyNextPath
            return
        }
    })

    var versionDir = ohSdkVersionDir(sdkPath, failIfUnknown)
    if (!versionDir)
        return {
            path: "unknown",
            hmsPath: "unknown",
            version: "unknown",
        }

    var basePath = path.join(sdkPath, "openharmony")
    if (!fs.existsSync(basePath))
        basePath = path.join(sdkPath, versionDir)

    const hmsPath = path.join(sdkPath, "hms") // Maybe use

    let sdkBaseComponentPath = path.join(basePath, `${sdkComponent}`)
    let sdkHmsComponentPath = path.join(hmsPath, `${sdkComponent}`)
    let version = undefined

    version = ohSdkVersion(path.join(basePath, OH_SDK_COMPONENT.ets), false)

    return {
        path: sdkBaseComponentPath,
        hmsPath: sdkHmsComponentPath,
        version: version,
    }
}

function ohSdkVersion(sdkEtsPath, failIfUnknown = true) {
    const ohUniPackagePath = path.join(sdkEtsPath, OH_UNI_PACKAGE_NAME)
    if (!fs.existsSync(ohUniPackagePath)) {
        if (failIfUnknown)
            throw Error(`OpenHarmony SDK '${OH_UNI_PACKAGE_NAME}' is not found at: ${sdkEtsPath}`)
        return undefined
    }
    const data = parseJsonSync(ohUniPackagePath)
    return data["version"]
}

function ohSdkVersionDir(sdkPath, failIfUnknown = true) {
    const getDirectories = fs.readdirSync(sdkPath)
        .filter(name => {
            // Skip backup directories and non-directory entries
            if (name.includes('.backup')) return false
            return fs.lstatSync(path.join(sdkPath, name)).isDirectory()
        })

    var sdkDirName=undefined
    var sdkMaxVer=0
    getDirectories.forEach( name => {
        const ver = ohSdkVersion(path.join(sdkPath, name, OH_SDK_COMPONENT.ets), false)
        const sdkVer = parseInt(ver, 10)
        if (sdkVer && sdkVer > sdkMaxVer) {
            sdkMaxVer = sdkVer
            sdkDirName = name
        }
    })

    if (!sdkDirName && failIfUnknown)
        throw Error(`OpenHarmony SDK is not found at: ${sdkPath}`)

    return sdkDirName
}

/**
 * Returns OpenHarmony SDK version object.
 */
export function parseOhSdkVersion(ohSdkVersion, failIfUnknown = true) {
    const match = ohSdkVersion.match(/^(\d+).(\d+).(\d+).(\d+)$/)
    if (match) {
        const version = match.splice(1)
        return {
            major: parseInt(version[0]),
            minor: parseInt(version[1]),
            revision: parseInt(version[2]),
            patch: parseInt(version[3])
        }
    }
    if (failIfUnknown)
        throw Error(`unknown OpenHarmony SDK version: ${ohSdkVersion}`)
    return undefined
}

/**
 * Transforms OpenHarmony SDK version to gitlab old package version format.
 *
 * @param ohSdkVersion OpenHarmony SDK version
 * @param oldFormat whether to transform to old format (three parts)
 * @param failIfUnknown whether to throw an exception if the version is unknown
 * @returns package version in format {major}.{minor}.{revision}[.patch]
 */
export function ohSdkVersionToPackageVersion(ohSdkVersion, oldFormat = false, failIfUnknown = true) {
    if (!oldFormat) {
        return ohSdkVersion
    }
    const version = parseOhSdkVersion(ohSdkVersion, failIfUnknown)
    return `${version.major}.${version.minor}.${version.revision}${version.patch}`
}

/**
 * Returns path to 'hdc' tool.
 */
export function hdc(failIfAbsent = true) {
    const sdkPath = ohConfDefault(false).sdkPath()
    const info = sdkInfo(sdkPath, OH_SDK_COMPONENT.toolchains)
    const hdcName = "hdc"
    let hdc = path.join(info.path, hdcName)
    hdc = platformName() === "windows" ? `${hdc}.exe` : hdc
    if (failIfAbsent && !fs.existsSync(hdc)) {
        Message.error(`hdc not found in '${info.path}'`)
        process.exit(1)
    }
    return hdc
}

// --- artifact version listing ---

/**
 * Lists artifact versions: available for download from the nexus raw
 * repository and installed at the default install locations.
 * @param artifact "sdk", "tools", or undefined to list both
 */
export async function listArtifactVersions(artifact) {
    const { Openlab } = await import("../../storage/openlab/openlab.mjs")
    const openlab = new Openlab()
    const downloadRoot = openlab.host().replace(/\/+$/, "")
    const packages = artifact === "sdk" ? ["ohos-sdk"]
        : artifact === "tools" ? ["command-line-tools"]
        : ["ohos-sdk", "command-line-tools"]
    for (const packageName of packages) {
        const installed = packageName === "ohos-sdk"
            ? { root: DEFAULT_SDK_PATH, versions: installedSdkVersions(DEFAULT_SDK_PATH) }
            : { root: DEFAULT_TOOLS_PATH, versions: installedToolsVersions(DEFAULT_TOOLS_PATH) }

        Message.info(`${packageName} versions available (${downloadRoot}/${packageName}):`)
        const versions = await openlab.listRawPackageVersions(packageName)
        versions.forEach(version => console.log(`  ${version}`))

        Message.info(`${packageName} versions installed (${displayPath(installed.root)}):`)
        if (installed.versions.length === 0) {
            console.log("  (none)")
        } else {
            installed.versions.forEach(version => console.log(`  ${version}`))
        }
    }
}

/**
 * Lists versions of the OpenHarmony SDKs installed under {@link sdkRoot}:
 * one version directory each, version read from its ets/oh-uni-package.json
 * (legacy layout: openharmony/ets/oh-uni-package.json).
 */
function installedSdkVersions(sdkRoot) {
    const versions = []
    if (!fs.existsSync(sdkRoot)) return versions
    for (const name of fs.readdirSync(sdkRoot)) {
        if (name.includes(".backup")) continue
        const dir = path.join(sdkRoot, name)
        if (!fs.lstatSync(dir).isDirectory()) continue
        let version
        try {
            version = ohSdkVersion(path.join(dir, OH_SDK_COMPONENT.ets), false)
                ?? ohSdkVersion(path.join(dir, "openharmony", OH_SDK_COMPONENT.ets), false)
        } catch (_) { /* malformed oh-uni-package.json — fall back to the directory name */ }
        versions.push(typeof version === "string" ? version : name)
    }
    return versions.sort(compareVersions)
}

/**
 * Lists the command-line tools version installed at {@link toolsRoot}
 * (single install location; version read from ohpm/package.json).
 */
function installedToolsVersions(toolsRoot) {
    const version = detectToolsVersion(toolsRoot)
    return version ? [version] : []
}

function displayPath(filePath) {
    const home = os.homedir()
    if (filePath === home) return "~"
    // require a path separator after home so /home/u does not collapse under homedir /home/user
    return filePath.startsWith(home + path.sep) ? `~${filePath.slice(home.length)}` : filePath
}

// --- command-line tools download ---

export async function downloadTools(options) {
    const destPath = options.destination
    const packageVersion = options.version
    const packageName = "command-line-tools"
    const fileName = `${packageName}.${packageVersion}.zip`

    const exists = fs.existsSync(destPath)

    if (exists) {
        if (!isEmptyDir(destPath)) {
            Message.info(`command-line tools ${chalk.yellowBright(packageVersion)} is found at ${chalk.yellowBright(destPath)}`)
        } else {
            Message.info(`command-line tools directory is empty. Proceeding with download...`)
        }
    }

    if (!exists || isEmptyDir(destPath)) {
        const { Openlab } = await import("../../storage/openlab/openlab.mjs")
        const openlab = new Openlab()
        await openlab.downloadRawArchive(
            packageName,
            packageVersion,
            fileName,
            destPath,
            null
        )
    }

    setBinPermissions(destPath)
}

function setBinPermissions(destPath) {
    try {
        const binDirs = [
            path.join(destPath, "ohpm/bin"),
            path.join(destPath, "hvigor/bin"),
        ];

        const ensureExec = (p) => {
            const stat = fs.statSync(p);
            const mode = (stat.mode & 0o777).toString(8);
            const hasExec = (stat.mode & 0o111) !== 0;
            if (!hasExec) {
                fs.chmodSync(p, 0o755);
                return true;
            }
            return false;
        };

        const walk = (dir) => {
            let changed = false;
            for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
                const fullPath = path.join(dir, entry.name);
                if (ensureExec(fullPath)) changed = true;
                if (entry.isDirectory()) {
                    if (walk(fullPath)) changed = true;
                }
            }
            return changed;
        };

        let changed = false;

        for (const binDir of binDirs) {
            if (!fs.existsSync(binDir)) continue;
            if (ensureExec(binDir)) changed = true;
            if (walk(binDir)) changed = true;
        }

        if (changed) {
            Message.success("Permissions set successfully.")
        }
    } catch (error) {
        Message.error("setting permissions:", error);
    }
}
