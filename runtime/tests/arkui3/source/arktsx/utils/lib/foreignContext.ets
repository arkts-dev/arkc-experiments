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

import { pointer } from '@koalaui/interop'

/**
 * Opaque platform handles passed from the native entry point through
 * StartApplication to ArkTS. Stored once during app init, then read
 * by native modules (haptics, graphics, etc.) that need JNI/Activity
 * handles on Android.
 *
 * Fields are platform-specific:
 *   Android: environment = JavaVM*, appContext = jobject (Activity)
 *   Other:   both nullptr (no-op)
 */
export class ForeignContextData {
  environment: pointer
  appContext: pointer

  constructor(environment: pointer, appContext: pointer) {
    this.environment = environment
    this.appContext = appContext
  }
}

/**
 * Singleton holder for platform handles. Set once during application
 * startup (via provideForeignContext), read by native modules.
 *
 * A static class field avoids module-level mutable `let` — the Coding
 * Standards permit one-time-init sentinels as static class fields when
 * the entire module exists solely to provide this singleton.
 */
class ForeignContextStore {
  static context: ForeignContextData | undefined = undefined
}

/**
 * Store platform handles for later retrieval by native modules.
 * Called during application init, after StartApplication passes
 * the ForeignContext struct through the ArkTS runtime.
 */
export function provideForeignContext(environment: pointer, appContext: pointer): void {
  ForeignContextStore.context = new ForeignContextData(environment, appContext)
}

/**
 * Retrieve the stored platform handles.
 * Returns undefined if provideForeignContext hasn't been called yet
 * (e.g., on platforms without ForeignContext support, or before init).
 */
export function getForeignContext(): ForeignContextData | undefined {
  return ForeignContextStore.context
}
