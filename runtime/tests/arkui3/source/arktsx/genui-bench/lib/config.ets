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

// Loads bench_config.json once at module init. All paths are relative to the package root
// (CWD when arkts run executes). No absolute paths -> works on any machine.
import { readFileSync } from "arktsx.io"

let _deepseekKeyPath: string = ""
let _glmKeyPath: string = ""
let _promptDir: string = ""
let _outputDir: string = ""

function load(): void {
    try {
        const raw = readFileSync("bench_config.json")
        const root = JSON.parseJsonElement(raw)
        const extract = (key: string): string => {
            const el = root.tryGetElement(key)
            if (el == undefined || el.jsonType != jsonx.JsonType.JsonString) {
                return ""
            }
            return el.asString()
        }
        _deepseekKeyPath = extract("deepseekKeyPath")
        _glmKeyPath = extract("glmKeyPath")
        _promptDir = extract("promptDir")
        _outputDir = extract("outputDir")
    } catch (e) {
        // Config file missing or broken — all paths empty; callers will fall back to error/default.
        console.log("[bench] bench_config.json not found or invalid — using defaults")
    }
}
load()

function readKey(path: string): string {
    try {
        return readFileSync(path)
    } catch (e) {
        return ""
    }
}

export function readDeepseekKey(): string {
    return readKey(_deepseekKeyPath)
}

export function readGlmKey(): string {
    return readKey(_glmKeyPath)
}

export function promptDir(): string {
    return _promptDir
}

export function outputDir(): string {
    return _outputDir
}
