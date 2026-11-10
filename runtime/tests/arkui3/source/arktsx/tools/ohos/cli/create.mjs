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

import path from 'path'
import fs from 'fs'
import url from 'url'
import { ohConfDefault } from './ohconf.mjs'
import { readApiVersion } from './download.mjs'
import { Message } from '../../utils/log/message.mjs'

const __dirname = path.dirname(url.fileURLToPath(import.meta.url))

/**
 * Substitute template placeholders.
 *
 *   {{appName}}    — application display name
 *   {{apiVersion}} — SDK version as a JSON literal:
 *                      API >= 24 → "20.0.49" (string, <apiVer>.<sdkMinor>.<sdkPatch>)
 *                      API <  24 → 20        (number, just <apiVer>)
 */
function substitute(content, vars) {
    for (const [key, value] of Object.entries(vars)) {
        content = content.replaceAll(`{{${key}}}`, value)
    }
    return content
}

/**
 * Resolve the templates directory:
 *   1. ../templates  (dev — oh-tool's own directory)
 *   2. ../../templates (bundled — dist/oh-tool.mjs relative)
 */
function resolveTemplatesDir() {
    const candidates = [
        path.join(__dirname, '..', 'templates'),
        path.join(__dirname, '..', '..', 'templates'),
    ]
    for (const dir of candidates) {
        if (fs.existsSync(dir)) return dir
    }
    Message.error('Cannot find templates directory')
    process.exit(1)
}

/**
 * Create project from templates.
 */
export async function create(options) {
    const projectRoot = path.resolve(options.path || path.join(process.cwd(), 'helloworld'))
    const appName = options.appName || path.basename(projectRoot)

    const conf = ohConfDefault(false)

    let apiVersion
    if (options.apiVersion) {
        apiVersion = options.apiVersion
    } else {
        const sdkPath = conf.sdkPath(false)
        const sdkVersion = conf.sdkVersion(false)
        if (sdkPath && sdkVersion) {
            const apiVer = readApiVersion(sdkPath)
            if (apiVer) {
                // Combine: <apiVer>.<sdkMinor>.<sdkPatch>
                const sdkParts = sdkVersion.split('.')
                const sdkMinor = sdkParts[1] || '0'
                const sdkPatch = sdkParts[3] || sdkParts[2] || '0'
                apiVersion = `${apiVer}.${sdkMinor}.${sdkPatch}`
            }
        }
        // Fallback: derive 3-part version from sdk_version
        if (!apiVersion && sdkVersion) {
            apiVersion = sdkVersion.split('.').slice(0, 3).join('.')
        }
    }
    if (!apiVersion) {
        Message.error('Cannot determine API version. Use -v/--api-version or set sdk_version in .ohconf.json.')
        process.exit(1)
    }

    if (!/^[a-zA-Z0-9_-]+$/.test(appName)) {
        Message.error(`Invalid app name: "${appName}". Use only alphanumeric characters, hyphens, and underscores.`)
        process.exit(1)
    }

    if (fs.existsSync(projectRoot) && fs.readdirSync(projectRoot).length > 0) {
        Message.error(`Output directory is not empty: ${projectRoot}`)
        process.exit(1)
    }

    // {{apiVersion}} must be a JSON literal — format depends on API level:
    //   API >= 24 → "20.0.49" (string, <apiVer>.<sdkMinor>.<sdkPatch>)
    //   API <  24 → 20        (number, just <apiVer>)
    const apiMajor = parseInt(apiVersion.split('.')[0])
    const apiVersionJson = apiMajor >= 24 ? `"${apiVersion}"` : `${apiMajor}`

    const vars = { appName, apiVersion: apiVersionJson }
    const templatesDir = resolveTemplatesDir()

    Message.info(`Creating project "${appName}" in ${projectRoot} (API ${apiVersion})`)

    let count = 0
    walk(templatesDir, '', (tplRelPath, fullPath) => {
        const targetRelPath = tplRelPath.replace(/^helloworld\//, '')
        const targetPath = path.join(projectRoot, targetRelPath)
        const dir = path.dirname(targetPath)
        if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true })

        // latin1 maps every byte 0x00-0xFF 1:1, so the round-trip is lossless for any file.
        const content = fs.readFileSync(fullPath).toString('latin1')
        fs.writeFileSync(targetPath, Buffer.from(substitute(content, vars), 'latin1'))
        count++
    })

    Message.success(`Project created: ${count} files`)
    Message.info(`Next: cd ${projectRoot} && oh-tool build -p .`)
}

function walk(dir, prefix, fn) {
    for (const name of fs.readdirSync(dir)) {
        const fullPath = path.join(dir, name)
        const relPath = prefix ? `${prefix}/${name}` : name
        if (fs.statSync(fullPath).isDirectory()) {
            walk(fullPath, relPath, fn)
        } else {
            fn(relPath, fullPath)
        }
    }
}
