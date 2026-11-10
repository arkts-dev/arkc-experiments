/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

import { spawnSync } from "child_process"
import fs from "fs"
import path from "path"
import os from "os"

function parseArgs(argv) {
    const args = {}
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i]
        if (arg.startsWith("--")) {
            let key, val
            const eqIdx = arg.indexOf("=")
            if (eqIdx !== -1) {
                key = arg.slice(2, eqIdx)
                val = arg.slice(eqIdx + 1)
            } else {
                key = arg.slice(2)
                val = argv[++i]
            }
            args[key] = val
        }
    }
    return args
}

function getKoalaRepo() {
    return process.env.KOALA_REPO || "https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/"
}

// Sanitize environment for curl: remove SSL_CERT_FILE / CURL_CA_BUNDLE if they
// point to non-existent files (e.g. stale emsdk paths), letting curl fall back
// to the system trust store.
function sanitizeEnv() {
    const env = { ...process.env };
    for (const key of ['SSL_CERT_FILE', 'CURL_CA_BUNDLE', 'REQUESTS_CA_BUNDLE']) {
        const val = env[key];
        if (val && !fs.existsSync(val)) {
            delete env[key];
        }
    }
    return env;
}

function downloadAndExtract(url, outDir, stripPrefix) {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "prebuilt-"))
    try {
        const zipName = path.basename(url)
        const zipPath = path.join(tmpDir, zipName)
        const extractDir = path.join(tmpDir, "extracted")

        // Download with curl
        const curlArgs = ["-fL", "--retry", "3", "--retry-delay", "5", "--progress-bar", "-o", zipPath, url]
        console.log(`Downloading ${url}`)
        const curlResult = spawnSync("curl", curlArgs, { stdio: "inherit", env: sanitizeEnv() })
        if (curlResult.status !== 0) {
            throw new Error(`curl failed with exit code ${curlResult.status}`)
        }

        // Extract with unzip
        console.log(`Extracting to ${extractDir}`)
        fs.mkdirSync(extractDir, { recursive: true })
        const unzipResult = spawnSync("unzip", ["-o", zipPath, "-d", extractDir], { stdio: "inherit" })
        if (unzipResult.status !== 0) {
            throw new Error(`unzip failed with exit code ${unzipResult.status}`)
        }

        // Handle strip-prefix
        fs.mkdirSync(outDir, { recursive: true })
        const srcDir = stripPrefix
            ? path.join(extractDir, stripPrefix.replace(/\/$/, ""))
            : extractDir

        if (stripPrefix && !fs.existsSync(srcDir)) {
            console.error(`Warning: prefix '${stripPrefix}' not found in archive, copying all contents`)
        }

        const actualSrc = (stripPrefix && fs.existsSync(srcDir)) ? srcDir : extractDir
        for (const item of fs.readdirSync(actualSrc)) {
            fs.cpSync(path.join(actualSrc, item), path.join(outDir, item), { recursive: true, force: true })
        }
        console.log(`Extracted to ${outDir}`)
    } finally {
        fs.rmSync(tmpDir, { recursive: true, force: true })
    }
}

function parseSkiaVersion(version) {
    console.log(version)
    const regexp = /m(\d+)-(\w+)(?:-(\d+))?/g
    const match = [...version.matchAll(regexp)]
    if (match === undefined || match.length === 0) {
        console.error(`invalid version: ${version}`)
        process.exit(1)
    }
    return {
        major: match[0][1],
        hash: match[0][2],
        minor: match[0][3] ?? "0",
    }
}

const args = parseArgs(process.argv.slice(2))

const version = args.version
const buildType = args["build-type"]
const machine = args.machine
const target = args.target

const { major, hash, minor } = parseSkiaVersion(version)
const libConfDash = target === "ohos" ? "-musl" : ""
const buildName = `${buildType}-${target}-${machine}${libConfDash}`
const outDir = path.join("prebuilt", version, buildName)
const skiaVersion = `m${major}-${hash}`
const archiveName = `Skia-${skiaVersion}-${target}-${buildType}-${machine}${libConfDash}.zip`

const url = `${getKoalaRepo()}skia-prebuilt/0.${major}.${minor}/${archiveName}`
downloadAndExtract(url, outDir, archiveName.replace('.zip', ''))
