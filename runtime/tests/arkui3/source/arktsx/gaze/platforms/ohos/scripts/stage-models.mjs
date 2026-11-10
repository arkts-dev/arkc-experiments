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

/**
 * Stages the ncnn models the gaze IRIS mode needs into assets/models — the
 * OHOS counterpart of the Android gradle copyGazeModels task. Run before
 * `arkui3 build -p ohos`: the runner packs the arkts.yml `assets:` entries
 * (models included) into the rawfile assets.zip, which ArktsXComponent
 * extracts to filesDir/assets at startup (ARKUI3_ASSETS_DIR).
 *
 * Only the IRIS-mode files are staged: SCRFD face detection + iris landmark.
 * The full ../cv/models tree (L2CS, MobileNet, Places365) is orders of
 * magnitude larger and unused by the mirror.
 */

import fs from 'fs'
import path from 'path'
import { fileURLToPath } from 'url'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const pkgRoot = path.resolve(__dirname, '..', '..', '..')
const cvModels = path.resolve(pkgRoot, '..', 'cv', 'models')
const assetsModels = path.resolve(pkgRoot, 'assets', 'models')

const MODEL_FILES = [
    'scrfd_500m_kps-opt2.param',
    'scrfd_500m_kps-opt2.bin',
    'iris_landmark.param',
    'iris_landmark.bin',
]

fs.mkdirSync(assetsModels, { recursive: true })
for (const modelFile of MODEL_FILES) {
    const src = path.join(cvModels, modelFile)
    if (!fs.existsSync(src)) {
        console.error(`missing model file: ${src} (run get-models in arktsx/cv)`)
        process.exit(1)
    }
    fs.copyFileSync(src, path.join(assetsModels, modelFile))
}
console.log(`staged ${MODEL_FILES.length} models -> ${assetsModels}`)
