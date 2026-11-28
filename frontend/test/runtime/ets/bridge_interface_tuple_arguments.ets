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

interface Input<T> { read(value: T): int; }
interface Specialized extends Input<[int, string]> {
    read(value: [int, string]): int { return value[0]; }
}
class Plain implements Specialized {}
class Reader implements Specialized {
    read(value: [int, string]): int { return value[0] + 1; }
}
function input(value: Input<[int, string]>): int { return value.read([41, "tuple"]); }
function specialized(value: Specialized): int { return value.read([41, "tuple"]); }
function main() {
    arktest.assertEQ(input(new Plain()), 41);
    arktest.assertEQ(specialized(new Plain()), 41);
    arktest.assertEQ(input(new Reader()), 42);
    arktest.assertEQ(specialized(new Reader()), 42);
}
