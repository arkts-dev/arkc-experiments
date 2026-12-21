/**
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

module accessor_update_setter_warning

class Counter {
    get value(): int { return 1; }
    set value(x: int) {
        this.value++;
        // @SuppressWarnings("W0024")
        --this.value;
    }
}

class GuardedCounter {
    get value(): int { return 1; }
    set value(x: int) {
        try {
            this.value++;
            // @SuppressWarnings("W0024")
            --this.value;
        } finally {}
    }
}

class CounterWithStorage {
    private stored: int = 0;
    get value(): int {
        if (this.stored < 0) { this.value = 0; }
        return this.stored;
    }
    set value(x: int) {
        if (this.value != x) { this.stored = x; }
    }
}

/* @@? 21:14 Warning Warning W0024: Assigning new value to the property inside its setter may lead to an endless loop. */
/* @@? 31:18 Warning Warning W0024: Assigning new value to the property inside its setter may lead to an endless loop. */
