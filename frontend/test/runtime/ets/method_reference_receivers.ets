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

class C { f(): int { return 1; } }

function same(x: Any, y: Any): boolean { return x === y; }

function nested(f: Function, g: Function) {
    arktest.assertTrue(same(f.toString, g.toString));
}

function main() {
    const n: int = 1;
    arktest.assertFalse(same(n.toFloat, n.toDouble));
    arktest.assertTrue(same(n.toFloat, n.toFloat));
    const obj = new C();
    nested(obj.f, obj.f);
}
