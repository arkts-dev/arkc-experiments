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

const { readdirSync, readFileSync, statSync } = require("node:fs")
const { join, resolve } = require("node:path")

const SRC_DIR = resolve(__dirname, 'src')
const SEARCH_DIRS = [
    SRC_DIR
]

function checkLicenseHeader(text) {
    return new RegExp(`Copyright \\(c\\) (\\d\\d\\d\\d-)?${new Date().getFullYear()} Huawei Device Co\\., Ltd\\.`).test(text)
}

function run() {
    SEARCH_DIRS.forEach(dir => {
        readdirSync(dir, { recursive: true }).forEach(chunk => {
            const fileName = join(dir, chunk)
            if (statSync(fileName).isDirectory()) {
                return
            }
            const text = readFileSync(fileName, 'utf-8')
            const result = checkLicenseHeader(text)
            if (!result) {
                console.error('License error in', fileName)
                process.exitCode = -1
            }
        })
    })
}

run()
