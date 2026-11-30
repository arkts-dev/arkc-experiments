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

class Parent { read(value: Object): Object { return value; } }
class Reader extends Parent {
    read(value: Object): string { return "override"; }
    read(...value: string[]): string { return "rest"; }
}
function throughParent(value: Parent): Object { return value.read("x"); }
function main(): void {
    const reader = new Reader();
    arktest.assertEQ(throughParent(reader), "override");
    arktest.assertEQ(reader.read("a", "b"), "rest");
}
