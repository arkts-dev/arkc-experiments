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
 * Host functions an extension may be granted. This file plays the part of "the
 * app's own API": ordinary ArkTS, compiled into the app's bytecode, reachable
 * from generated code only through the manifest the generator is given.
 *
 * Its compiled record name is `arktsx.capability.test.hostlib.HostFns`.
 */
export class HostFns {
    static maxOf(a: int, b: int): int {
        return a > b ? a : b
    }

    static minOf(a: int, b: int): int {
        return a < b ? a : b
    }

    static greet(name: String): String {
        return "hello, " + name
    }

    static stringLength(text: String): int {
        return text.length
    }

    static mix(a: double, b: double): double {
        return (a + b) / 2.0
    }
}

/** The same logic the generator emits for `abs`, compiled by arkts for comparison. */
export class Reference {
    static absLike(x: int): int {
        if (x < 0) {
            return 0 - x
        }
        return x
    }

    static negateLike(x: double): double {
        return 0.0 - x
    }
}
