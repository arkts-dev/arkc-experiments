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

// get_models.mjs — fetch the demo's bundled .glb models from the koala
// artifact repo (nexus) into this directory. Large binary models are not
// committed; small ones (Fox, AnimatedMorphCube) are. The script is a no-op
// when every model is already present, so it is safe to run before builds.
//
//   node assets/models/get_models.mjs
//
// Environment: KOALA_REPO overrides the artifact repo base URL.

import { spawnSync } from "child_process"
import fs from "fs"
import path from "path"
import os from "os"
import { fileURLToPath } from "node:url"

const MODELS_VERSION = "v1"
const ARCHIVE_NAME = `scene-models-${MODELS_VERSION}.zip`

// Models fetched from the artifact repo (large, gitignored). Small models
// committed next to this script are not listed here.
const FETCHED_MODELS = [
    "Fox.glb",
    "FlightHelmet.glb",
]

function getKoalaRepo() {
    return process.env.KOALA_REPO || "https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/"
}

const scriptDir = path.dirname(fileURLToPath(import.meta.url))

const missing = FETCHED_MODELS.filter((name) => !fs.existsSync(path.join(scriptDir, name)))
if (missing.length === 0) {
    process.exit(0)
}

const url = `${getKoalaRepo()}scene-models/${MODELS_VERSION}/${ARCHIVE_NAME}`
const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "scene-models-"))
try {
    const zipPath = path.join(tmpDir, ARCHIVE_NAME)
    console.log(`[scene-models] downloading ${url}`)
    const curl = spawnSync("curl", ["-fL", "--retry", "3", "--retry-delay", "5", "--progress-bar", "-o", zipPath, url], {
        stdio: "inherit",
    })
    if (curl.status !== 0) {
        throw new Error(
            `curl failed with exit code ${curl.status} — if the artifact is missing, ` +
                `publish it with: node assets/models/upload.mjs --upload`,
        )
    }
    const extractDir = path.join(tmpDir, "extracted")
    fs.mkdirSync(extractDir, { recursive: true })
    const unzip = spawnSync("unzip", ["-q", zipPath, "-d", extractDir], { stdio: "inherit" })
    if (unzip.status !== 0) throw new Error(`unzip failed with exit code ${unzip.status}`)

    // The archive may wrap its contents in a single top-level directory.
    const entries = fs.readdirSync(extractDir)
    const root = entries.length === 1 && fs.statSync(path.join(extractDir, entries[0])).isDirectory()
        ? path.join(extractDir, entries[0])
        : extractDir
    for (const name of missing) {
        const src = path.join(root, name)
        if (!fs.existsSync(src)) throw new Error(`${name} not found in ${ARCHIVE_NAME}`)
        fs.copyFileSync(src, path.join(scriptDir, name))
        console.log(`[scene-models] installed ${name}`)
    }
} finally {
    fs.rmSync(tmpDir, { recursive: true, force: true })
}
