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

class Base { read(): Object { return "base"; } }
class Middle extends Base { override read(): Middle { return this; } }
class Child extends Middle { override read(): Child { return this; } }

function fromBase(x: Base): Object { return x.read(); }
function fromMiddle(x: Middle): Middle { return x.read(); }
function compareEntries(a: Base, b: Child): void {
    arktest.assertFalse(a.read === b.read);
    arktest.assertFalse(a.read == b.read);
    arktest.assertTrue(a.read === a.read);
}

function main() {
    const child = new Child();
    arktest.assertTrue(fromBase(child) === child);
    arktest.assertTrue(fromMiddle(child) === child);
    compareEntries(child, child);
}
