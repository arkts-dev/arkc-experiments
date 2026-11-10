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

/**
 * Determines which subset of dependencies the plugin must include.
 *
 * - [LIB]: production build; exclude devDependencies of the current package.
 * - [TEST]: include devDependencies of the current package only.
 *
 * The value is read from the `ARKTS_BUILD_TARGET` environment variable.
 * When unset (or empty), the target defaults to [LIB], so the plugin works
 * without any environment configuration in the common production case.
 *
 * Any explicit value other than `"lib"` is treated as [TEST] (so `test`,
 * `develop`, etc. all include devDependencies).
 */
internal enum class BuildTarget {
    LIB,
    TEST;

    val includesDevDependencies: Boolean get() = this == TEST

    companion object {
        const val ENV_VAR = "ARKTS_BUILD_TARGET"

        fun fromEnvironment(env: Map<String, String>): BuildTarget {
            val raw = env[ENV_VAR]?.trim()
            return if (raw.isNullOrEmpty() || raw == "lib") LIB else TEST
        }
    }
}
