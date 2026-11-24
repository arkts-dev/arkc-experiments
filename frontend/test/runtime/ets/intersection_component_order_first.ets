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

interface S { read(x: string): int }
interface N { read(x: int): int }
class Both implements S, N {
    read(x: string): int { return 0; }
    read(x: int): int { return x; }
}
function value(input: S): int {
    if (input instanceof N) { return input.read(5); }
    return 0;
}
function main() { arktest.assertEQ(value(new Both()), 5); }
