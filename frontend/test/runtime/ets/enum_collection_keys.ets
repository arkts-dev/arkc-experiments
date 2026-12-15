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

enum Key { First = 1, Second = 1 }

function main() {
    const entries = new Map<Any, string>();
    entries.set(Key.First, "first");
    entries.set(Key.Second, "second");
    entries.set(1, "raw");
    arktest.assertEQ(entries.size, 3);
    arktest.assertEQ(entries.get(Key.First), "first");
    arktest.assertEQ(entries.get(Key.Second), "second");
    arktest.assertEQ(entries.get(1), "raw");
}
