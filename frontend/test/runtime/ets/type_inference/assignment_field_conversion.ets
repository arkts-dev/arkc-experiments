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

class Reading { value: double = 0.0; }

function materialize(r: Reading, i: int): boolean {
    const value: Object = (r.value = i);
    return value instanceof double;
}

function readBack(r: Reading, i: int): boolean {
    r.value = i;
    const value: Object = r.value;
    return value instanceof double;
}

function main() {
    const r = new Reading();
    arktest.assertTrue(readBack(r, 7));
    arktest.assertEQ(r.value, 7.0);
    arktest.assertTrue(materialize(r, 8));
    arktest.assertEQ(r.value, 8.0);
}
