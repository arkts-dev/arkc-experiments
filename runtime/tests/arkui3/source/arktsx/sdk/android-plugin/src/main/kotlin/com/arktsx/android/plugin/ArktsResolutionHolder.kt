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

package com.arkts.android.plugin

import java.io.File

/**
 * Transport object installed on `Settings.extensions` by the settings plugin
 * and read by the project plugin. Carries the resolution result so the
 * project plugin does not have to re-run discovery.
 */
internal class ArktsResolutionHolder(
    val resolution: ResolutionResult,
    val rootPackageName: String,
    val packageConfig: com.arkts.android.plugin.model.PackageConfig,
    val packageGraph: com.arkts.android.plugin.model.PackageGraph,
    /** ArkTS project root (parent of `platforms/android/`). */
    val arktsProjectDir: File,
) {
    companion object {
        const val NAME = "__arkts_resolution__"
    }
}
