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

import crypto from "crypto"
import { globSync } from "glob"
import fs from "fs"
import path from "path"


const HASH_PROVIDER_INITIAL_DATA = "hash-1"

export class HashProvider {
    constructor(algorithm) {
        this.hashObject = crypto.createHash(algorithm)
        this.data(HASH_PROVIDER_INITIAL_DATA)
    }

    data(data) {
        this.hashObject.update(data)
    }

    file(filePath) {
        this.hashObject.update(fs.readFileSync(filePath))
    }

    tsLikeConfig(filePath) {
        const dir = path.dirname(filePath)
        const configText = fs.readFileSync(filePath)
        const config = JSON.parse(configText)
        const include = Array.isArray(config.include) ? config.include.map(it => path.join(dir, it)) : []
        const exclude = Array.isArray(config.exclude) ? config.exclude.map(it => path.join(dir, it)) : []
        const allFiles = globSync(include, { ignore: exclude, nodir: true }).sort()

        this.data(configText)
        allFiles.forEach(it => this.file(it))
    }

    versionInfo(filePath) {
        const config = JSON.parse(fs.readFileSync(filePath))
        this.data(`ver-${config.version ?? "nover"}`)
    }

    digest() {
        return this.hashObject.digest("hex")
    }
}
