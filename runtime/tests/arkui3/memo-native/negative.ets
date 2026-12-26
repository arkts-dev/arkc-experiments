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

module conversions
import { memo } from 'arkui.incremental.runtime.annotations';
@memo
function special(x: int): int { return x; }
function ordinary(x: int): int { return x; }
function wantsMemo(@memo cb: (v: int) => int): void {}
function wantsPlain(cb: (v: int) => int): void {}
function check(): void {
    const plain = ordinary;
    const decorated = special;
    wantsMemo(plain);
    wantsPlain(decorated);
}

function collision(@memo action: () => int): void {}
function collision(action: (x: int, y: int) => int): void {}
class Base {
    @memo run(value: int): int { return value; }
}
class Derived extends Base {
    override run(value: int): int { return value + 1; }
}
