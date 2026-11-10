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

import { DeviceInfo as NativeDeviceInfo } from "./generated"
import { getForeignContext } from "arktsx.utils"

// Lazy one-shot: hand the platform handles from ForeignContext (JavaVM* +
// Activity jobject on Android, nullptr elsewhere) to the native device
// module, mirroring the haptics module's ensureNativeContext(). Called on
// first use of every facade factory below.
class NativeContextGuard {
    static initialized: boolean = false
}

export function ensureNativeContext(): void {
    if (NativeContextGuard.initialized) return
    const context = getForeignContext()
    if (context) {
        NativeContextGuard.initialized = true
        NativeDeviceInfo.setForeignContext(context.environment, context.appContext)
    }
    // No context in the store yet: stay unlatched so a later call retries.
    // First use can legitimately race app init (StartApplication hands the
    // ForeignContext over just before the entry point runs) — latching on an
    // empty read would leave the module context-less forever.
}
