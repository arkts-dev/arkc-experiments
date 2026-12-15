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

/*---
tags: [not-a-test, compile-only]
---*/

export final class Action implements Function {
    unsafeCall(...args: FixedArray<Any>): Any { return undefined; }
}

export final class Entry extends Integral {
    toByte(): byte { return 0; }
    toShort(): short { return 0; }
    toInt(): int { return 0; }
    toLong(): long { return 0; }
    toFloat(): float { return 0.0f; }
    toDouble(): double { return 0.0; }
}

export interface Callback extends Function {}
