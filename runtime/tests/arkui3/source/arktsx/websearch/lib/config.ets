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

import { Process } from "arktsx.io"
import { GoogleSearchOptions } from "./google"
import { YandexSearchOptions } from "./yandex"

function envValue(name: string): string {
    return Process.current().getEnv(name).trim()
}

/**
 * GOOGLE_API_KEY + GOOGLE_CSE_ID; returns undefined when either is missing.
 */
export function googleSearchOptionsFromEnv(): GoogleSearchOptions | undefined {
    const apiKey = envValue("GOOGLE_API_KEY")
    const engineId = envValue("GOOGLE_CSE_ID")
    if (apiKey.length === 0 || engineId.length === 0) {
        return undefined
    }
    const options = new GoogleSearchOptions()
    options.apiKey = apiKey
    options.engineId = engineId
    return options
}

/**
 * YANDEX_API_KEY + YANDEX_FOLDER_ID; returns undefined when either is missing.
 */
export function yandexSearchOptionsFromEnv(): YandexSearchOptions | undefined {
    const apiKey = envValue("YANDEX_API_KEY")
    const folderId = envValue("YANDEX_FOLDER_ID")
    if (apiKey.length === 0 || folderId.length === 0) {
        return undefined
    }
    const options = new YandexSearchOptions()
    options.apiKey = apiKey
    options.folderId = folderId
    return options
}
