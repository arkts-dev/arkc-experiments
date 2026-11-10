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

// upload-models.mjs — Package the vendored ncnn model weights in models/ into a
// zip and publish it to the koala artifact repo, mirroring the URL/versioning
// scheme used by third-party/ncnn/upload.mjs.
//
//   node upload-models.mjs --upload            # full set (dev / app runtime)
//   node upload-models.mjs --upload --test     # CI subset (scrfd_10g only)
//   node upload-models.mjs --version=1.0.1 --upload
//
// Two archives are published under cv-models/<version>/:
//
//   cv-models-<version>.zip      (MODEL_FILES)
//   cv-models-test-<version>.zip (TEST_MODEL_FILES)
//
// The `test` variant carries only the weights the CI test suite actually loads
// (test/index.test.ets runs frame-ops, native, and face-detector; gaze-detector
// is not wired into index.test.ets). Keeping it separate avoids forcing CI to
// download the 47 MB gaze model and other app-only weights.
//
// Each archive is laid out so get-models.mjs can strip a single top-level
// directory and land the weights directly under models/:
//
//   cv-models-<version>.zip
//   └── cv-models-<version>/
//       ├── scrfd_10g_kps-opt2.param
//       ├── scrfd_10g_kps-opt2.bin
//       ├── ...
//
// Credentials: OPENLAB_USERNAME / OPENLAB_PASSWORD (basic auth), or
// NEXUS_NPM_PASS (a pre-encoded `Basic ...` token). This script only uploads
// when --upload is passed; the default is a dry run.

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
            let key, val
            const eqIdx = arg.indexOf("=")
            if (eqIdx !== -1) {
                key = arg.slice(2, eqIdx)
                val = arg.slice(eqIdx + 1)
            } else {
                key = arg.slice(2)
                const next = argv[i + 1]
                if (next !== undefined && !next.startsWith("--")) {
                    val = next
                    i++
                } else {
                    val = true // bare flag (e.g. --upload, --test)
                }
            }
            args[key] = val
        }
    }
    return args
}

function getKoalaRepo() {
    return process.env.KOALA_REPO || "https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/"
}

// The weights the CI test suite actually loads: face-detector.test.ets needs the
// SCRFD 10g face detector (test/face.rgb is committed alongside the tests).
const TEST_MODEL_FILES = [
    "scrfd_10g_kps-opt2.param",
    "scrfd_10g_kps-opt2.bin",
    "l2cs_gaze360_resnet50.param",
    "l2cs_gaze360_resnet50.bin",
]

// The weights actually wired into the app. Note that consumers are not limited
// to the cv module itself: iris_landmark is loaded by arktsx/chat's
// gaze-controller.ets (the default gaze mode), so grepping only cv/lib and
// cv/src understates what ships. places365_fp32 (and its label files) is
// vendored on disk but referenced by no code, so it stays excluded.
// aesthetic_nima: the L2 aesthetic prior of arktsx.aesthetics' cascade —
// NIMA MobileNet converted via the onnxsim → onnx2torch → pnnx (fp32) chain
// in convert-aesthetic-model.md, verified faithful against onnxruntime.
// (The SPbU parity ensemble + YOLOv8 UI detector weights are NOT here: they
// live in their own aesthetics-models-<ver>.zip managed by
// arktsx/aesthetics/{get,upload}-models.mjs.)
const MODEL_FILES = [
    "scrfd_10g_kps-opt2.param",
    "scrfd_10g_kps-opt2.bin",
    "scrfd_500m_kps-opt2.param",
    "scrfd_500m_kps-opt2.bin",
    "l2cs_gaze360_resnet50.param",
    "l2cs_gaze360_resnet50.bin",
    "iris_landmark.param",
    "iris_landmark.bin",
    "mobilenetv2.param",
    "mobilenetv2.bin",
    "mobilenet_labels.txt",
    "aesthetic_nima.param",
    "aesthetic_nima.bin",
]

const args = parseArgs(process.argv.slice(2))

// Keep this in lockstep with get-models.mjs: a default upload must land on the
// version a default download fetches, or publishing silently misses consumers.
const version = args.version || "1.1.0"
const doUpload = args.upload !== undefined
const isTest = args.test !== undefined

const scriptDir = path.dirname(fileURLToPath(import.meta.url))
const modelsDir = path.join(scriptDir, "models")
const files = isTest ? TEST_MODEL_FILES : MODEL_FILES
const archiveBase = isTest ? `cv-models-test-${version}` : `cv-models-${version}`
const archiveName = `${archiveBase}.zip`

if (!fs.existsSync(modelsDir) || !fs.statSync(modelsDir).isDirectory()) {
    console.error(`models/ not found at ${modelsDir}`)
    process.exit(1)
}

const missing = files.filter((name) => !fs.existsSync(path.join(modelsDir, name)))
if (missing.length > 0) {
    console.error(`Missing model files in ${modelsDir}: ${missing.join(", ")}`)
    process.exit(1)
}

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "cv-models-upload-"))
const stageDir = path.join(tmpDir, archiveBase)
const zipPath = path.join(tmpDir, archiveName)
try {
    fs.mkdirSync(stageDir, { recursive: true })
    for (const name of files) {
        fs.copyFileSync(path.join(modelsDir, name), path.join(stageDir, name))
    }

    console.log(`Packaging ${modelsDir} -> ${archiveName} (${files.length} files)`)
    const zipResult = spawnSync("zip", ["-rq", zipPath, archiveBase], { cwd: tmpDir, stdio: "inherit" })
    if (zipResult.status !== 0) {
        throw new Error(`zip failed with exit code ${zipResult.status}`)
    }
    const zipSize = fs.statSync(zipPath).size
    console.log(`Archive size: ${(zipSize / 1024 / 1024).toFixed(1)} MB`)

    const url = `${getKoalaRepo()}cv-models/${version}/${archiveName}`
    if (!doUpload) {
        console.log(`Dry run: would upload ${zipPath} -> ${url}`)
        console.log("Pass --upload and set OPENLAB_USERNAME/OPENLAB_PASSWORD (or NEXUS_NPM_PASS) to publish.")
        process.exit(0)
    }

    // Credentials must never appear on the command line (they'd be visible via
    // ps(1)). Write them into a 0600 curl config file instead, and drop -k so TLS
    // verification uses the system CA bundle.
    const configPath = path.join(tmpDir, "curl.conf")
    const configLines = [
        "--silent",
        "--show-error",
        "--fail",
        "--max-time 7200",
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
    configLines.push(`--upload-file ${zipPath}`)
    configLines.push(`--url ${url}`)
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
