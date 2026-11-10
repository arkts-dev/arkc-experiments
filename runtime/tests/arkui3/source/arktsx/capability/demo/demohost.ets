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

/**
 * The demo app's own API — the surface an extension it writes for itself may
 * reach. Ordinary ArkTS, compiled into the app, invisible to generated code
 * unless the host table grants it by name.
 *
 * These are ArkTS types (`long`, `double`); the host table names the pandasm
 * types they lower to (`i64`, `f64`), which is the vocabulary a generated
 * program is written in.
 */
export class DemoTools {
    static absOf(value: long): long {
        return value < 0 ? -value : value
    }

    static maxOf(a: long, b: long): long {
        return a > b ? a : b
    }

    static minOf(a: long, b: long): long {
        return a < b ? a : b
    }

    static clamp(value: double, low: double, high: double): double {
        if (value < low) {
            return low
        }
        if (value > high) {
            return high
        }
        return value
    }
}
