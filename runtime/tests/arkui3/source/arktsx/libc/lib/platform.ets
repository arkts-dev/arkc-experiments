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

import { LibcNativeModule } from "./generated"

export enum OS {
    Unknown,
    OpenHarmony,
    Harmony,
    Android,
    Linux,
    Windows,
    MacOS,
    IOS,
    Web,
}

export class Platform {
    static get os(): OS {
        const result = LibcNativeModule._PlatformOS_CurrentOS()
        switch (result) {
            case 0: return OS.Unknown
            case 1: return OS.OpenHarmony
            case 2: return OS.Harmony
            case 3: return OS.Android
            case 4: return OS.Linux
            case 5: return OS.Windows
            case 6: return OS.MacOS
            case 7: return OS.IOS
            case 8: return OS.Web
            default: return OS.Unknown
        }
    }
    static isMobile(): boolean {
        return Platform.os == OS.Android || Platform.os == OS.OpenHarmony || Platform.os == OS.IOS
    }
    static isDesktop(): boolean {
        return Platform.os == OS.Windows || Platform.os == OS.Linux || Platform.os == OS.MacOS
    }
    /**
     * Returns the system locale as a BCP 47 language tag (e.g. "en-US", "ar", "zh-Hans-CN").
     * Uses setlocale/getenv on Linux/macOS. On OHOS, setlocale reads the system-configured
     * locale. Falls back to "en-US" if unavailable.
     */
    static getSystemLocale(): string {
        return LibcNativeModule._PlatformOS_GetSystemLocale()
    }
}
