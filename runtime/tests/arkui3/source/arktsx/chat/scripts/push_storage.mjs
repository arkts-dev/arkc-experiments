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

import { program } from 'commander'
import { fileURLToPath } from 'url'
import path from 'path'
import fs from 'fs'
import os from 'os'
import { log, info, warn, error } from '../../framework/platforms/ohos/scripts/log.mjs'
import { init as initOhRun, runHdc } from '../../tools/ohos/cli/run.mjs'

const __dirname = path.dirname(fileURLToPath(import.meta.url))

initOhRun({ projectRoot: path.join(__dirname, '..', 'platforms', 'ohos') })

const APP_TITLES = {
    "chat": "Harmony Assist",
    "demo": "ArkUI3 Demo"
}
const STORAGE_NAME = "storage.json"
const DEVICE_STORAGE_PATH = `/data/app/el2/100/base/com.huawei.arkui3.chat/files/${STORAGE_NAME}`

/**
 * In order to set/override an arbitrary app storage key/value pair, export env variable of this format:
 * export arkui3_app_storage_<key>="<value>"
 *
 * For example:
 * export arkui3_app_storage_darkColorScheme="true"
 * export arkui3_app_storage_inputHistory="/flight Moscow Beijing,/show,/map"
 */
const ENV_VAR_STORAGE_KEY_PREFIX = "arkui3_app_storage_"

const ENV_VARS = [
    "GLM_API_KEY",
    "DEEPSEEK_API_KEY",
    "LITELLM_API_KEY",
    "OPENROUTER_API_KEY",
    "GRASP_PROXY"
]

const SENSITIVE_ENV_VARS = [
    "GLM_API_KEY",
    "DEEPSEEK_API_KEY",
    "LITELLM_API_KEY",
    "OPENROUTER_API_KEY",
    "arkui3_app_storage_glmVisionKey",
    "arkui3_app_storage_glmImageGenKey",
    "arkui3_app_storage_visionApiUrl",
    "arkui3_app_storage_imageGenApiUrl"
]

// Endpoint URLs whose secret sits in the userinfo (https://user:token@proxy/…):
// masking these keeps the host readable and drops only the credentials.
const SENSITIVE_URL_KEYS = [
    "visionApiUrl",
    "imageGenApiUrl"
]

// Storage keys whose value is a secret: the main key, the per-variant keys the
// vision and image-generation endpoints use, and those endpoint URLs
// themselves. (Entries here are masked in every listing, so a new secret key
// must be added as it is introduced.)
const SENSITIVE_STORAGE_KEYS = [
    "apiKey",
    "glmVisionKey",
    "glmImageGenKey",
    ...SENSITIVE_URL_KEYS
]

const HISTORY_DEFAULT = [
    'Tell me the story of Raccoons in the Ancient China',
    'Show me the current Chinese market overview',
    'Help me plan my trip from Hangzhou to Hongqiao',
    "/flight Moscow Beijing",
    "/show",
    "/map"
]

function createTempFilePath() {
    const now = new Date()
    const timestamp = now.toISOString().replace(/[:.]/g, '-').replace('T', '_').split('.')[0]
    return `/tmp/storage_${timestamp}.json`
}

function createTempFile() {
    const file = createTempFilePath()
    fs.writeFileSync(file, '[]')
    return file
}

function readStorageFromDevice() {
    const file = createTempFilePath()
    runHdc(`file recv "${DEVICE_STORAGE_PATH}" "${file}"`)
    if (!fs.existsSync(file)) {
        return undefined
    }
    const content = fs.readFileSync(file, 'utf-8')
    const data = toEntries(JSON.parse(content))

    fs.unlinkSync(file)

    return !data || data.length === 0 ? undefined : data
}

function getHostStoragePath(appName) {
    const appTitle = APP_TITLES[appName] || appName
    return `${os.homedir()}/.local/share/${appTitle}/${STORAGE_NAME}`
}

function readStorageFromHost(appName) {
    const file = getHostStoragePath(appName)
    if (!fs.existsSync(file)) {
        return undefined
    }
    const content = fs.readFileSync(file, 'utf-8')
    const data = toEntries(JSON.parse(content))

    return !data || data.length === 0 ? undefined : data
}

function getStorageValue(storage, key) {
    const entry = storage.find(e => e.key === key)
    return entry ? entry.value : undefined
}

// Base origin of the internal LiteLLM proxy; keep in sync with
// arktsx/llm/lib/utils.ets and smarty/src/smarty/plugins/vision/index.ts.
const LITELLM_PROXY_BASE = "https://llm-proxy.nn.bz-openlab.ru:10443"

const API_URLS = {
    glm: "https://open.bigmodel.cn/api/paas/v4/chat/completions",
    deepseek: "https://api.deepseek.com/v1/chat/completions",
    openrouter: "https://openrouter.ai/api/v1/chat/completions",
    litellm: `${LITELLM_PROXY_BASE}/v1/chat/completions`
}

function parseValue(value) {
    // Treat comma-separated values as array
    if (value.includes(',')) {
        return value.split(',').map(v => parseValue(v.trim()))
    }

    if (value === 'true') return true
    if (value === 'false') return false

    return value
}

const KEY_SOURCES = new Map([])

function buildStorage(deviceStorage, hostStorage) {
    const glmKey = process.env.GLM_API_KEY
    const deepseekKey = process.env.DEEPSEEK_API_KEY
    const litellmKey = process.env.LITELLM_API_KEY
    const openrouterKey = process.env.OPENROUTER_API_KEY
    const graspProxy = process.env.GRASP_PROXY

    const newStorage = []
    const keysToAdd = new Set()

    const getValue = (key) => {
        // 1) Check env var
        const envKey = `${ENV_VAR_STORAGE_KEY_PREFIX}${key}`
        if (process.env[envKey]) {
            KEY_SOURCES.set(key, `${envKey}`)
            return { source: 'env', value: parseValue(process.env[envKey]) }
        }

        // 2) Check host storage
        if (hostStorage) {
            const entry = hostStorage.find(e => e.key === key)
            if (entry) {
                KEY_SOURCES.set(key, 'host storage')
                return { source: 'host', value: entry.value }
            }
        }

        // 3) Check device storage
        if (deviceStorage) {
            const entry = deviceStorage.find(e => e.key === key)
            if (entry) {
                KEY_SOURCES.set(key, 'device storage')
                return { source: 'device', value: entry.value }
            }
        }
        return { source: undefined, value: undefined }
    }

    // Check if provider/apiKey are explicitly set via arkui3_app_storage_ prefix.
    // If so, skip automatic derivation from GLM/DEEPSEEK env vars so the
    // user can mix providers (e.g. DeepSeek for text, GLM for vision).
    const explicitProvider = process.env[`${ENV_VAR_STORAGE_KEY_PREFIX}provider`]
    const explicitApiKey = process.env[`${ENV_VAR_STORAGE_KEY_PREFIX}apiKey`]

    const hasApiKey = (glmKey && glmKey.length > 0) || (deepseekKey && deepseekKey.length > 0) || (litellmKey && litellmKey.length > 0) || (openrouterKey && openrouterKey.length > 0)

    if (hasApiKey && !explicitProvider && !explicitApiKey) {
        let provider = "deepseek"
        let apiKey = deepseekKey

        if (litellmKey && litellmKey.length > 0) {
            provider = "litellm"
            apiKey = litellmKey
        } else if (glmKey && glmKey.length > 0) {
            provider = "glm"
            apiKey = glmKey
        } else if (openrouterKey && openrouterKey.length > 0) {
            provider = "openrouter"
            apiKey = openrouterKey
        }

        newStorage.push({ key: "apiUrl", value: API_URLS[provider] })
        KEY_SOURCES.set("apiUrl", `derived from ${provider.toUpperCase()}_API_KEY`)
        keysToAdd.add("apiUrl")

        newStorage.push({ key: "provider", value: provider })
        KEY_SOURCES.set("provider", `derived from ${provider.toUpperCase()}_API_KEY`)
        keysToAdd.add("provider")

        if (apiKey && apiKey.length > 0) {
            newStorage.push({ key: "apiKey", value: apiKey })
            KEY_SOURCES.set("apiKey", `${provider.toUpperCase()}_API_KEY`)
            keysToAdd.add("apiKey")
        }
    }

    if (graspProxy && graspProxy.length > 0) {
        newStorage.push({ key: "graspProxy", value: graspProxy })
        KEY_SOURCES.set("graspProxy", "GRASP_PROXY")
        keysToAdd.add("graspProxy")
    }

    for (const [key, value] of Object.entries(process.env)) {
        if (key.startsWith(ENV_VAR_STORAGE_KEY_PREFIX) && value && value.length > 0) {
            const storageKey = key.substring(ENV_VAR_STORAGE_KEY_PREFIX.length)
            const storageValue = parseValue(value)
            newStorage.push({ key: storageKey, value: storageValue })
            KEY_SOURCES.set(storageKey, `${key}`)
            keysToAdd.add(storageKey)
        }
    }

    // inputHistory default - if not set by env, host, or device
    const inputHistoryVal = getValue('inputHistory')
    if (!inputHistoryVal.value) {
        KEY_SOURCES.set('inputHistory', 'default')
        newStorage.push({
            key: 'inputHistory',
            value: HISTORY_DEFAULT
        })
        keysToAdd.add('inputHistory')
    }

    // Merge remaining entries from host storage
    if (hostStorage) {
        hostStorage.forEach(entry => {
            if (!keysToAdd.has(entry.key)) {
                newStorage.push(entry)
                KEY_SOURCES.set(entry.key, 'host storage')
                keysToAdd.add(entry.key)
            }
        })
    }

    // Merge remaining entries from device storage
    if (deviceStorage) {
        deviceStorage.forEach(entry => {
            if (!keysToAdd.has(entry.key)) {
                newStorage.push(entry)
                KEY_SOURCES.set(entry.key, 'device storage')
            }
        })
    }

    return newStorage
}

// Same rule as redactProxyKey() in arktsx/chat/lib/config.ets: a URL that
// carries user:token@ credentials has no business being logged in full. The
// scheme has to be stepped over first, since its own ':' comes before the '@'.
function redactProxyUrl(url) {
    if (typeof url !== 'string') return url
    const schemeEnd = url.indexOf('://')
    const start = schemeEnd < 0 ? 0 : schemeEnd + 3
    const slashIdx = url.indexOf('/', start)
    const end = slashIdx < 0 ? url.length : slashIdx
    const atIdx = url.lastIndexOf('@', end - 1)
    const colonIdx = url.indexOf(':', start)
    if (atIdx < 0 || colonIdx < 0 || colonIdx > atIdx) return url
    return url.substring(0, colonIdx + 1) + '****' + url.substring(atIdx)
}

function maskSensitiveValues(storage) {
    return storage.map(entry => {
        if (SENSITIVE_URL_KEYS.includes(entry.key)) {
            return { key: entry.key, value: redactProxyUrl(entry.value) }
        }
        if (SENSITIVE_STORAGE_KEYS.includes(entry.key)) {
            const masked = entry.key === 'apiKey' && entry.value.startsWith('sk-') ? 'sk-***' : '***'
            return { key: entry.key, value: masked }
        }
        return entry
    })
}

function pushStorage(showOnly, appName, force) {
    const deviceStorage = readStorageFromDevice()
    const hostStorage = readStorageFromHost(appName)

    if (deviceStorage && !force) {
        log(`\nApp storage already exists on device (use --force to overwrite):`)
        info(JSON.stringify(maskSensitiveValues(deviceStorage), null, 2))
        return
    }

    const newStorage = buildStorage(deviceStorage, hostStorage)

    const logAndPerform = (msg, action = undefined) => {
        log(msg)
        info(JSON.stringify(fromEntries(maskSensitiveValues(newStorage)), null, 2))
        action?.()
    }

    if (showOnly) {
        logAndPerform("\nApp storage will be pushed to device:")

        log("\nSources (priority order):")

        log(`\n  1. Device storage: ${DEVICE_STORAGE_PATH}`)
        if (deviceStorage)
            info("     exists")
        else
            warn("     missing")

        log(`\n  2. Default env vars: ${ENV_VARS.join(', ')}`)
        ENV_VARS.forEach(reportEnvVar)

        log(`\n  3. Dynamic env vars with prefix: ${ENV_VAR_STORAGE_KEY_PREFIX}<key>`)
        for (const [key, value] of Object.entries(process.env)) {
            if (key.startsWith(ENV_VAR_STORAGE_KEY_PREFIX))
                reportEnvVar(key)
        }

        log(`\n  4. Host storage: ${getHostStoragePath(appName)}`)
        const hostStoragePath = getHostStoragePath(appName)
        if (fs.existsSync(hostStoragePath))
            log("     exists")
        else
            warn("     missing")

        log("\n  5. Hardcoded defaults")

        log("\nApplied:\n")
        const maxKeyLen = Math.max(...Array.from(KEY_SOURCES.keys()).map(k => k.length))
        log(`  ${"[key]".padEnd(maxKeyLen)}    [source]`)
        for (const [key, source] of KEY_SOURCES) {
            info(`  ${key.padEnd(maxKeyLen)}    ${source}`)
        }
        return
    }

    const tempFile = createTempFile()
    fs.writeFileSync(tempFile, JSON.stringify(fromEntries(newStorage), null, 2))
    logAndPerform(`\nPushing app storage to ${DEVICE_STORAGE_PATH}...`, () => {
        runHdc(`file send "${tempFile}" "${DEVICE_STORAGE_PATH}"`)
        runHdc(`shell "chmod 666 ${DEVICE_STORAGE_PATH}"`)
    })
    fs.unlinkSync(tempFile)
}

function reportEnvVar(name) {
    const value = process.env[name]
    if (!value || value.length === 0) {
        warn(`     ${name} unset`)
    } else {
        const isSensitive = SENSITIVE_ENV_VARS.includes(name)
        const displayValue = isSensitive ? '***' : value
        info(`     ${name}=${displayValue}`)
    }
}

function toEntries(storage) {
    if (storage === null || typeof storage !== 'object') return undefined
    if (Array.isArray(storage)) return storage
    return Object.entries(storage).map(array => ({ key: array[0], value: array[1] }))
}

function fromEntries(storage) {
    const result = {}
    storage.forEach(entry => { result[entry.key] = entry.value })
    return result
}

program
    .description('Push app persistence storage settings to OHOS device')
    .option('-s, --show', 'show the settings without pushing to device')
    .option('-f, --force', 'force push even if storage already exists on device')
    .option('-a, --app-name <name>', 'provide the app name', "chat")
    .action((options) => {
        pushStorage(options.show, options.appName, options.force)
    })

program.parse()
