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
import json5 from "json5"
import url from "url"
import { lazy, parseJsonSync, platformPath } from "../../utils/filesystem/files.mjs"
import { OH_SDK_COMPONENT, sdkInfo } from "./download.mjs"
import { platformName } from "../../utils/system.mjs"
import { Message } from "../../utils/log/message.mjs"

const __dirname = path.dirname(url.fileURLToPath(import.meta.url))

const LZ_DEFAULT_OHCONF_PATH = lazy(() => {
    for (const rel of ["./.ohconf.json", "../.ohconf.json", "./ohos-sdk/.ohconf.json", "../ohos-sdk/.ohconf.json"]) {
        const candidate = path.join(__dirname, rel)
        if (fs.existsSync(candidate)) return candidate
    }
    return undefined
})

export const PROJECT_MOD_APP = "app"
export const PROJECT_MOD_TEST = "test"

// env variable variants in priority order
const OHOS_SDK_ENV_VARIANTS = [
    "DEVECO_SDK_HOME",
    "HOS_SDK_HOME",
    "OHOS_SDK_HOME"
]

// env variable variants for command-line tools, in priority order
const OHOS_TOOLS_ENV_VARIANTS = [
    "DEVECO_TOOLS_HOME",
    "OHOS_TOOLS_HOME"
]

// default install root and per-artifact destinations used when neither
// .ohconf.json nor env vars provide a path
export const OPENHARMONY_HOME = path.join(os.homedir(), "OpenHarmony")
export const DEFAULT_SDK_PATH = path.join(OPENHARMONY_HOME, "sdk")
export const DEFAULT_TOOLS_PATH = path.join(OPENHARMONY_HOME, "tools")

/**
 * Provides access to ".ohconf.json" data specified by {@link ohConfPath}.
 */
export function ohConf(ohConfPath, failIfAbsent = true) {
    if (ohConfPath === undefined) {
        // 1) cwd/.ohconf.json
        const cwdConf = path.join(process.cwd(), ".ohconf.json")
        ohConfPath = fs.existsSync(cwdConf) ? cwdConf : LZ_DEFAULT_OHCONF_PATH()
    }
    if (ohConfPath) {
        ohConfPath = path.resolve(ohConfPath)
        if (!fs.existsSync(ohConfPath)) {
            if (failIfAbsent) {
                Message.error(`Can't find .ohconf.json by path: ${ohConfPath}`)
                process.exit(1)
            }
            ohConfPath = undefined
        }
    }
    const ohConf = {
        /**
         * Returns this config's path.
         */
        config: ohConfPath,

        /**
         * Returns OpenHarmony SDK version defined in the config.
         *
         * @param failIfAbsent whether to fail if the version is not found
         */
        sdkVersion: (failIfAbsent = true) => {
            return ohConfValue(ohConfPath, "sdk_version", false, failIfAbsent)
        },

        /**
         * Returns OpenHarmony command-line tools version.
         *
         * Detects version from installed tools first (ohpm/package.json),
         * then falls back to "tools_version" in .ohconf.json.
         *
         * @param failIfAbsent whether to fail if the version is not found
         */
        toolsVersion: (failIfAbsent = true) => {
            const configValue = ohConfValue(ohConfPath, "tools_version", false, false)
            if (configValue) return configValue
            const toolsRoot = ohConf.toolsPath(false)
            if (toolsRoot) {
                const detected = detectToolsVersion(toolsRoot)
                if (detected) return detected
            }
            return ohConfValue(ohConfPath, "tools_version", false, failIfAbsent)
        },

        /**
         * Returns OpenHarmony SDK path.
         *
         * @param failIfAbsent whether to fail if SDK is not found
         */
        sdkPath: (failIfAbsent = true) => {
            let result
            if (ohConf.config) {
                result = ohConf.value("sdk_path", true, false)
                if (result && fs.existsSync(result))
                    return result
            }
            for (const name of OHOS_SDK_ENV_VARIANTS) {
                result = platformPath(process.env[name])
                if (fs.existsSync(result))
                    return result
            }
            // Default location
            result = DEFAULT_SDK_PATH
            if (fs.existsSync(result))
                return result
            if (failIfAbsent) {
                Message.error(`Can't find OpenHarmony SDK path in ${ohConf.config}`)
                process.exit(1)
            }
            return undefined
        },

        /**
         * Returns OpenHarmony command-line tools (CLT) path.
         *
         * Falls back to OHOS_TOOLS_ENV_VARIANTS env vars when '.ohconf.json'
         * is missing or does not contain "tools_path".
         *
         * @param failIfAbsent whether to fail if CLT is not found
         */
        toolsPath: (failIfAbsent = true) => {
            let result
            if (ohConf.config) {
                result = ohConf.value("tools_path", true, false)
                if (result && fs.existsSync(result))
                    return result
            }
            for (const name of OHOS_TOOLS_ENV_VARIANTS) {
                result = platformPath(process.env[name])
                if (fs.existsSync(result))
                    return result
            }
            // Default location
            result = DEFAULT_TOOLS_PATH
            if (fs.existsSync(result))
                return result
            if (failIfAbsent) {
                Message.error(`Can't find OpenHarmony command-line tools path (set {tools_path} in .ohconf.json or one of: ${OHOS_TOOLS_ENV_VARIANTS.join(", ")})`)
                process.exit(1)
            }
            return undefined
        },

        /**
         * Returns the path to the HDC tool in the OpenHarmony SDK.
         *
         * @param failIfAbsent whether to fail if HDC is not found
         */
        hdcPath: (failIfAbsent = true) => {
            const sdkPath = ohConf.sdkPath()
            const info = sdkInfo(sdkPath, OH_SDK_COMPONENT.toolchains)
            const hdcName = "hdc"
            let hdc = path.join(info.path, hdcName)
            hdc = platformName() === "windows" ? `${hdc}.exe` : hdc
            if (failIfAbsent && !fs.existsSync(hdc)) {
                Message.error(`Can't find HDC in ${info.path}`)
                process.exit(1)
            }
            return hdc
        },

        /**
         * Returns a value of the {@link key} in the ["path"] group.
         *
         * @param key a single string key, or an array of string keys
         * @param failIfAbsent whether to fail if the key is not found
         */
        path: (key, failIfAbsent = true) => {
            if (!ohConf.config) {
                if (failIfAbsent) {
                    Message.error(`Can't find path for key: ${key}`)
                    process.exit(1)
                }
                return undefined
            }
            const keys = key.constructor === Array ? ["path", ...key] : ["path", key]
            return ohConfValue(ohConfPath, keys, true, failIfAbsent)
        },

        /**
         * Returns a value of the {@link key} in the ["name"] group.
         *
         * @param key a single string key, or an array of string keys
         * @param failIfAbsent whether to fail if the key is not found
         */
        name: (key, failIfAbsent = true) => {
            if (!ohConf.config) {
                if (failIfAbsent) {
                    Message.error(`Can't find name for key: ${key}`)
                    process.exit(1)
                }
                return undefined
            }
            const keys = key.constructor === Array ? ["name", ...key] : ["name", key]
            return ohConfValue(ohConfPath, keys, false, failIfAbsent)
        },

        /**
         * Returns a value of the {@link key}.
         *
         * @param key a single string key, or an array of string keys
         * @param asPath whether to treat the value as path
         * @param failIfAbsent whether to fail if the key is not found
         */
        value: (key, asPath = false, failIfAbsent = true) => {
            return ohConfValue(ohConfPath, key, asPath, failIfAbsent)
        }
    }
    return ohConf
}

/**
 * Returns {@link ohConf} with default path.
 */
export function ohConfDefault(failIfAbsent = true) {
    return ohConf(undefined, failIfAbsent)
}

/**
 * Propagates OHOS_SDK_HOME to DEVECO_SDK_HOME and OHOS_BASE_SDK_HOME
 * when those env vars are not already set.
 */
export function propagateOhosSdkEnv() {
    const ohosSdkHome = process.env["OHOS_SDK_HOME"]
    if (ohosSdkHome) {
        if (!process.env["DEVECO_SDK_HOME"])
            process.env["DEVECO_SDK_HOME"] = ohosSdkHome
        if (!process.env["OHOS_BASE_SDK_HOME"])
            process.env["OHOS_BASE_SDK_HOME"] = ohosSdkHome
    }
}

/**
 * Detects the command-line tools version from an installed tools directory.
 *
 * Reads the version from ohpm/package.json.
 *
 * @param toolsRoot path to the installed tools directory
 * @returns detected version string, or undefined
 */
export function detectToolsVersion(toolsRoot) {
    const ohpmPkgPath = path.join(toolsRoot, "ohpm", "package.json")
    if (fs.existsSync(ohpmPkgPath)) {
        try {
            const data = parseJsonSync(ohpmPkgPath)
            if (data.version) return data.version
        } catch (_) { /* fall through */ }
    }
    return undefined
}

/**
 * Reads a value from the config file.
 *
 * Env var overrides: `OHCONF_<key>` takes precedence over config file value.
 * For array keys, e.g.:
 * `OHCONF_path_toolchains` overrides `["path", "toolchains"]`,
 * `OHCONF_name_module` overrides `["name", "module"]`.
 */
function ohConfValue(ohConfPath, key, asPath = false, failIfAbsent = true) {
    const envKey = key.constructor === Array ? key.join('_') : key
    const envVar = `OHCONF_${envKey}`
    if (process.env[envVar]) {
        let value = process.env[envVar]
        if (asPath) {
            if (value.startsWith("~/") || value === "~") {
                value = path.join(os.homedir(), value.slice(1))
            }
            if (!path.isAbsolute(value)) {
                value = path.resolve(value)
            }
            return value
        }
        return value
    }

    if (!ohConfPath) {
        if (failIfAbsent) {
            Message.error(`Can't find value for key: ${key}`)
            process.exit(1)
        }
        return undefined
    }
    const parsePath = (pathValue) => {
        if (pathValue.startsWith("~/") || pathValue === "~") {
            pathValue = path.join(os.homedir(), pathValue.slice(1))
        }
        if (path.isAbsolute(pathValue)) return pathValue
        const root = path.resolve(path.dirname(ohConfPath))
        return path.normalize(path.join(root, pathValue))
    }
    const content = parseJsonSync(ohConfPath)
    let value = undefined

    if (key.constructor === Array) {
        try {
            value = content
            key.forEach(k => value = value[k])
        } catch (e) {
        }
    }
    else {
        value = content[key]
    }
    if (!value) {
        if (failIfAbsent) {
            Message.error(`Can't find {${key}} in ${ohConfPath}`)
            process.exit(1)
        }
        return undefined
    }
    if (value.constructor === Array) {
        const arr = []
        value.forEach(v => arr.push(asPath ? parsePath(v) : v))
        return arr
    }
    if (value.startsWith("$ohconf:")) {
        const refOhConfPath = path.join(path.dirname(ohConfPath), value.substring("$ohconf:".length))
        return ohConfValue(refOhConfPath, key, asPath, failIfAbsent)
    }
    if (asPath) {
        return parsePath(value)
    }
    return value
}

/**
 * Supplements {@link ohConf} data with project settings.
 *
 * It's possible that ".ohconf.json" does not exist at all, in which case only the project settings themselves are taken into account.
 *
 * @param ohConfPath path to ".ohconf.json"
 * @param projectRoot optional project root (defaults to "ohConfPath" dirname, or CWD)
 */
export function ohProjectConf(ohConfPath, projectRoot = undefined) {
    if (ohConfPath === undefined) ohConfPath = LZ_DEFAULT_OHCONF_PATH()
    const _ohConf = ohConf(ohConfPath, false)

    const ensureProjectRoot = (root, log = false) => {
        // rely on project settings only
        const hasBuildProfile = fs.existsSync(path.join(root, "build-profile.json5"))
        const hasAppScope = fs.existsSync(path.join(root, "AppScope/app.json5"))
        if (hasBuildProfile && hasAppScope)
            return true
        if (log) {
            const missing = []
            if (!hasBuildProfile) missing.push("build-profile.json5")
            if (!hasAppScope) missing.push("AppScope/app.json5")
            Message.error(`project root is invalid: ${root} (missing: ${missing.join(", ")})`)
        }
        return false
    }
    if (projectRoot) {
        if (!ensureProjectRoot(projectRoot, true))
            process.exit(1)
    } else {
        if (_ohConf.config)
            projectRoot = path.dirname(_ohConf.config)

        if (!ensureProjectRoot(projectRoot))
            projectRoot = process.cwd()

        if (!ensureProjectRoot(projectRoot, true))
            process.exit(1)
    }

    const lzBuildProfile = lazy(() => {
        const data = fs.readFileSync(path.join(projectRoot, "build-profile.json5"), { encoding: 'utf8' })
        return json5.parse(data)
    })

    const lzModuleName = lazy(() => {
        const content = lzBuildProfile()
        return content["modules"][0]["name"]
    })

    const lzModulePath = lazy(() => {
        const content = lzBuildProfile()
        return content["modules"][0]["srcPath"]
    })

    const lzBundleName = lazy(() => {
        const data = fs.readFileSync(path.join(projectRoot, "AppScope/app.json5"), { encoding: 'utf8' })
        const content = json5.parse(data)
        return content["app"]["bundleName"]
    })

    const lzAppAbilityName = lazy(() => {
        const data = fs.readFileSync(path.join(projectRoot, `${lzModulePath()}/src/main/module.json5`), { encoding: 'utf8' })
        const content = json5.parse(data)
        return content["module"]["abilities"][0]["name"]
    })

    const lzTestAbilityName = lazy(() => {
        const data = fs.readFileSync(path.join(projectRoot, `${lzModulePath()}/src/ohosTest/module.json5`), { encoding: 'utf8' })
        const content = json5.parse(data)
        return content["module"]["abilities"][0]["name"]
    })

    return {
        /**
         * Project root
         */
        root: projectRoot,

        /**
         * Project main module name
         */
        moduleName: (mod = PROJECT_MOD_APP) => lzModuleName() + (mod === PROJECT_MOD_TEST ? "_test" : ""),

        /**
         * Project main module src path (relative to the project root)
         */
        modulePath: () => lzModulePath(),

        /**
         * Project bundle name
         */
        bundleName: () => lzBundleName(),

        /**
         * Project main ability name
         *
         * @param mod project mode: "app", "test"
         */
        abilityName: (mod = PROJECT_MOD_APP) => {
            if (mod === PROJECT_MOD_APP)
                return lzAppAbilityName()
            if (mod === PROJECT_MOD_TEST)
                return lzTestAbilityName()
            return undefined
        },

        /**
         * Project HAP file path
         *
         * @param mod project mode: "app", "test"
         */
        hapPath: (mod = PROJECT_MOD_APP) => {
            if (mod === PROJECT_MOD_APP)
                return path.join(projectRoot,
                    `${lzModulePath()}/build/default/outputs/default/${lzModuleName()}-default-signed.hap`)
            if (mod === PROJECT_MOD_TEST)
                return path.join(projectRoot,
                    `${lzModulePath()}/build/default/outputs/ohosTest/${lzModuleName()}-ohosTest-signed.hap`)
            return undefined
        },

        /**
         * Project APP pack file path (signed)
         */
        appPath: () => path.join(projectRoot, "build/outputs/default/app-default-signed.app"),

        /**
         * @override
         */
        config: _ohConf.config,

        /**
         * @override
         */
        sdkVersion: (failIfAbsent = true) => {
            return _ohConf.sdkVersion(failIfAbsent)
        },

        /**
         * @override
         */
        toolsVersion: (failIfAbsent = true) => {
            return _ohConf.toolsVersion(failIfAbsent)
        },

        /**
         * @override
         */
        sdkPath: (failIfAbsent = true) => {
            return _ohConf.sdkPath(failIfAbsent)
        },

        /**
         * @override
         */
        hdcPath: (failIfAbsent = true) => {
            return _ohConf.hdcPath(failIfAbsent)
        },

        /**
         * @override
         */
        toolsPath: (failIfAbsent = true) => {
            return _ohConf.toolsPath(failIfAbsent)
        },

        /**
         * @override
         */
        path: (key, failIfAbsent = true) => {
            return _ohConf.path(key, failIfAbsent)
        },

        /**
         * @override
         */
        name: (key, failIfAbsent = true) => {
            return _ohConf.name(key, failIfAbsent)
        },

        /**
         * @override
         */
        value: (key, asPath = false, failIfAbsent = true) => {
            return _ohConf.value(key, asPath, failIfAbsent)
        }
    }
}

export function ensureExists(fileOrDirPath, create = false) {
    if (create)
        fs.mkdirSync(fileOrDirPath, { recursive: true })
    if (!fs.existsSync(fileOrDirPath)) {
        Message.error(`Can't find ${fileOrDirPath}`)
        process.exit(1)
    }
    return fileOrDirPath
}
