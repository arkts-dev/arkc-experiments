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

// upload-models.mjs — Package the SPbU parity-converted aesthetic weights in
// models/ into aesthetics-models-<ver>.zip and publish it to the koala
// artifact repo, mirroring ../cv/upload-models.mjs (separate archive: the
// aesthetics weights are ~460 MB).
//
//   node upload-models.mjs                  # dry run (stage + zip, report URL)
//   node upload-models.mjs --upload         # publish (needs credentials)
//   node upload-models.mjs --version=1.0.0 --upload
//
// Credentials: OPENLAB_USERNAME / OPENLAB_PASSWORD (basic auth) or
// NEXUS_NPM_PASS (a pre-encoded `Basic ...` token). Never on the command
// line — written into a 0600 curl config like cv's uploader.

import { spawnSync } from "child_process"
import fs from "fs"
import path from "path"
import os from "os"
import { fileURLToPath } from "url"

function parseArgs(argv) {
    const args = {}
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i]
        if (arg.startsWith("--")) {
            const eqIdx = arg.indexOf("=")
            if (eqIdx !== -1) {
                args[arg.slice(2, eqIdx)] = arg.slice(eqIdx + 1)
            } else {
                args[arg.slice(2)] = true
            }
        }
    }
    return args
}

function getKoalaRepo() {
    return process.env.KOALA_REPO || "https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/"
}

const VENDORS = ["apple", "google", "huawei", "microsoft", "samsung"]

// The weights this archive carries: every vendor pair + the YOLOv8 detector,
// taken from models/<name>/<version>/. Layout inside the zip is flat per
// model dir (resnet50-<v>/model.*, yolov8-ui21/model.*) plus regenerated
// SHA256SUMS and catalog.json — matching what get-models.mjs consumes.
const args = parseArgs(process.argv.slice(2))

// Keep in lockstep with get-models.mjs: a default upload must land on the
// version a default download fetches.
const version = args.version || "1.0.0"
const doUpload = args.upload !== undefined

const scriptDir = path.dirname(fileURLToPath(import.meta.url))
const modelsDir = path.join(scriptDir, "models")
const archiveBase = `aesthetics-models-${version}`
const archiveName = `${archiveBase}.zip`

const wanted = []
for (const v of VENDORS) {
    wanted.push([`resnet50-${v}`, path.join(modelsDir, `resnet50-${v}`, version)])
}
wanted.push(["yolov8-ui21", path.join(modelsDir, "yolov8-ui21", version)])

const missing = []
for (const [name, dir] of wanted) {
    for (const f of ["model.param", "model.bin", "manifest.json"]) {
        if (!fs.existsSync(path.join(dir, f))) {
            missing.push(`${name}/${f}`)
        }
    }
}
if (missing.length > 0) {
    console.error(`Missing model files in ${modelsDir} (run get-models.mjs or the parity pipeline first):`)
    console.error("  " + missing.join("\n  "))
    process.exit(1)
}

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "aesthetics-models-upload-"))
const stageDir = path.join(tmpDir, archiveBase)
const zipPath = path.join(tmpDir, archiveName)
try {
    fs.mkdirSync(stageDir, { recursive: true })
    for (const [name, dir] of wanted) {
        fs.mkdirSync(path.join(stageDir, name))
        for (const f of ["model.param", "model.bin", "manifest.json"]) {
            fs.copyFileSync(path.join(dir, f), path.join(stageDir, name, f))
        }
    }
    const sums = spawnSync(
        "sh",
        ["-c", `cd '${stageDir}' && find . -type f \\( -name '*.param' -o -name '*.bin' -o -name 'manifest.json' \\) ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum`],
        { encoding: "utf8" }
    )
    if (sums.status !== 0) {
        throw new Error("sha256sum failed")
    }
    fs.writeFileSync(path.join(stageDir, "SHA256SUMS"), sums.stdout)
    const catalog = {
        name: "aesthetics-models",
        version,
        ncnn: "c189d88-r2",
        provenance: "SPbU llm-for-gui Stage-6 models, parity-converted (see arktsx/aesthetics/models manifests)",
        models: {
            resnet50: VENDORS,
            "yolov8-ui21": { classes: 21 },
        },
    }
    fs.writeFileSync(path.join(stageDir, "catalog.json"), JSON.stringify(catalog, null, 1))

    console.log(`Packaging ${modelsDir} -> ${archiveName}`)
    const zipResult = spawnSync("zip", ["-rq", zipPath, archiveBase], { cwd: tmpDir, stdio: "inherit" })
    if (zipResult.status !== 0) {
        throw new Error(`zip failed with exit code ${zipResult.status}`)
    }
    const zipSize = fs.statSync(zipPath).size
    console.log(`Archive size: ${(zipSize / 1024 / 1024).toFixed(1)} MB`)

    const url = `${getKoalaRepo()}aesthetics-models/${version}/${archiveName}`
    if (!doUpload) {
        console.log(`Dry run: would upload ${zipPath} -> ${url}`)
        console.log("Pass --upload and set OPENLAB_USERNAME/OPENLAB_PASSWORD (or NEXUS_NPM_PASS) to publish.")
        process.exit(0)
    }

    // Credentials never on the command line (visible via ps(1)): 0600 curl
    // config; TLS verified against the system trust store.
    const configPath = path.join(tmpDir, "curl.conf")
    const configLines = [
        "--silent",
        "--show-error",
        "--fail",
        "--max-time 14400",
        "--speed-limit 256",
        "--speed-time 300",
        "--request PUT",
        "--header Content-Type: application/zip",
    ]
    if (process.env.NEXUS_NPM_PASS) {
        configLines.push(`--header Authorization: Basic ${process.env.NEXUS_NPM_PASS}`)
    } else if (process.env.OPENLAB_USERNAME && process.env.OPENLAB_PASSWORD) {
        configLines.push(`--user ${process.env.OPENLAB_USERNAME}:${process.env.OPENLAB_PASSWORD}`)
    } else {
        console.error("Missing credentials: set OPENLAB_USERNAME/OPENLAB_PASSWORD or NEXUS_NPM_PASS")
        process.exit(1)
    }
    configLines.push(`--upload-file ${zipPath}`, `--url ${url}`)
    fs.writeFileSync(configPath, configLines.join("\n") + "\n", { mode: 0o600 })

    console.log(`Uploading ${archiveName} -> ${url}`)
    const curlResult = spawnSync("curl", ["--config", configPath], { stdio: "inherit" })
    if (curlResult.status !== 0) {
        throw new Error(`curl upload failed with exit code ${curlResult.status}`)
    }
    console.log(`Uploaded ${url}`)
} finally {
    fs.rmSync(tmpDir, { recursive: true, force: true })
}
