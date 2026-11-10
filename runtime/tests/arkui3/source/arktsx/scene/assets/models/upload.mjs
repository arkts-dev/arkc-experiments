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

// upload.mjs — package the gitignored demo models into scene-models-<v>.zip
// and publish it to the koala artifact repo, mirroring the filament/ncnn
// prebuilt scheme. Default is a dry run; pass --upload to publish.
//
//   node assets/models/upload.mjs --upload
//
// Credentials: OPENLAB_USERNAME / OPENLAB_PASSWORD (basic auth), or
// NEXUS_NPM_PASS (a pre-encoded `Basic ...` token).

import { spawnSync } from "child_process"
import fs from "fs"
import path from "path"
import os from "os"
import { fileURLToPath } from "node:url"
import { stageOssNotices } from "../../../../scripts/oss-notices.mjs"

const MODELS_VERSION = "v1"
const ARCHIVE_BASE = `scene-models-${MODELS_VERSION}`
const ARCHIVE_NAME = `${ARCHIVE_BASE}.zip`

// What goes into the artifact: the gitignored large models only.
const MODELS = [
    "Fox.glb",
    "FlightHelmet.glb",
]

const doUpload = process.argv.includes("--upload")

function getKoalaRepo() {
    return process.env.KOALA_REPO || "https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/"
}

const scriptDir = path.dirname(fileURLToPath(import.meta.url))

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "scene-models-upload-"))
const stageDir = path.join(tmpDir, ARCHIVE_BASE)
const zipPath = path.join(tmpDir, ARCHIVE_NAME)
try {
    fs.mkdirSync(stageDir, { recursive: true })
    for (const name of MODELS) {
        const src = path.join(scriptDir, name)
        if (!fs.existsSync(src)) throw new Error(`${name} not found in ${scriptDir}`)
        fs.copyFileSync(src, path.join(stageDir, name))
    }

    // Licenses: the models are CC0/CC-BY glTF sample assets; the manifest
    // records the attribution for redistribution.
    stageOssNotices({
        artifact: "scene-models",
        stageDir: stageDir,
        rootDir: fileURLToPath(new URL("../../../..", import.meta.url)),
    })

    console.log(`Packaging ${MODELS.join(", ")} -> ${ARCHIVE_NAME}`)
    const zip = spawnSync("zip", ["-rq", zipPath, ARCHIVE_BASE], { cwd: tmpDir, stdio: "inherit" })
    if (zip.status !== 0) throw new Error(`zip failed with exit code ${zip.status}`)

    const url = `${getKoalaRepo()}scene-models/${MODELS_VERSION}/${ARCHIVE_NAME}`
    if (!doUpload) {
        console.log(`Dry run: would upload ${zipPath} -> ${url}`)
        process.exit(0)
    }

    // Credentials must never appear on the command line (they'd be visible via
    // ps(1)); write them into a 0600 curl config file instead, mirroring
    // third-party/filament/upload.mjs.
    const configPath = path.join(tmpDir, "curl.conf")
    const configLines = [
        "--fail",
        "--retry 3",
        "--retry-delay 5",
        "--progress-bar",
        `--upload-file ${zipPath}`,
        `--url ${url}`,
    ]
    if (process.env.NEXUS_NPM_PASS) {
        configLines.push(`--header Authorization: ${process.env.NEXUS_NPM_PASS}`)
    } else if (process.env.OPENLAB_USERNAME && process.env.OPENLAB_PASSWORD) {
        configLines.push(`--user ${process.env.OPENLAB_USERNAME}:${process.env.OPENLAB_PASSWORD}`)
    } else {
        throw new Error("no credentials: set NEXUS_NPM_PASS or OPENLAB_USERNAME/OPENLAB_PASSWORD")
    }
    fs.writeFileSync(configPath, configLines.join("\n") + "\n", { mode: 0o600 })

    console.log(`Uploading ${zipPath} -> ${url}`)
    const curl = spawnSync("curl", ["--config", configPath], { stdio: "inherit" })
    if (curl.status !== 0) throw new Error(`curl upload failed with exit code ${curl.status}`)
    console.log("Uploaded.")
} finally {
    fs.rmSync(tmpDir, { recursive: true, force: true })
}
