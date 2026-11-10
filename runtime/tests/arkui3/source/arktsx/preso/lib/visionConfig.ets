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

/**
 * Persistent vision-judge (L3) settings, editable from the presenter console
 * (`vision model|key|endpoint`) and re-read on the next launch so the LLM
 * wiring survives restarts. Stored as JSON in `~/.arktsx-vision.json`.
 */

import { Process, readFileSync, writeFileSync } from "arktsx.io"
import { VisionJudgeConfig, visionJudgeConfigFromEnv } from "arktsx.aesthetics"

/** Static store (per coding standards — no module-level `let`). */
export class VisionConfig {
    static model: string = ""
    static apiKey: string = ""
    static endpoint: string = ""

    static path(): string {
        const home = Process.current().getEnv("HOME")
        return (home.length > 0 ? home : ".") + "/.arktsx-vision.json"
    }

    static load(): void {
        let text: string = ""
        try {
            text = readFileSync(VisionConfig.path())
        } catch (_missing) {
            return // no saved config yet
        }
        if (text.length === 0) return
        const root = JSON.parseJsonElement(text)
        VisionConfig.model = root.tryGetElement("model")?.asString() ?? ""
        VisionConfig.apiKey = root.tryGetElement("apiKey")?.asString() ?? ""
        VisionConfig.endpoint = root.tryGetElement("endpoint")?.asString() ?? ""
    }

    static save(): void {
        const root = new jsonx.JsonElement()
        root.setElement("model", jsonx.JsonElement.createString(VisionConfig.model))
        root.setElement("apiKey", jsonx.JsonElement.createString(VisionConfig.apiKey))
        root.setElement("endpoint", jsonx.JsonElement.createString(VisionConfig.endpoint))
        writeFileSync(VisionConfig.path(), JSON.stringifyJsonElement(root))
    }

    static status(): string {
        const model = VisionConfig.model.length > 0 ? VisionConfig.model : "(default)"
        const endpoint = VisionConfig.endpoint.length > 0 ? VisionConfig.endpoint : "(default)"
        const key = VisionConfig.apiKey.length > 0 ? "set" : "unset"
        return `vision: model=${model} endpoint=${endpoint} key=${key}`
    }

    /**
     * The judge config for a new cascade: the persisted fields win, the
     * environment fills whatever is unset. Undefined when no key is available.
     */
    static toJudgeConfig(): VisionJudgeConfig | undefined {
        const env = visionJudgeConfigFromEnv()
        const apiKey = VisionConfig.apiKey.length > 0 ? VisionConfig.apiKey : (env?.apiKey ?? "")
        if (apiKey.length === 0) return undefined
        const config = new VisionJudgeConfig()
        config.apiKey = apiKey
        config.model = VisionConfig.model.length > 0 ? VisionConfig.model : (env?.model ?? "")
        config.endpoint = VisionConfig.endpoint.length > 0 ? VisionConfig.endpoint : (env?.endpoint ?? "")
        config.anthropicFormat = config.endpoint.endsWith("/v1/messages")
        if (config.anthropicFormat) {
            config.maxTokens = 8192
        }
        return config
    }
}
