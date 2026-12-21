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

let calls = 0;
function nilValue(): null { calls = calls + 1; return null; }
function other(): int { calls = calls + 1; return 2; }
function defer(value: int): () => int {
    return (): int => nilValue() === null ? value : other();
}
function main(): void {
    let value = nilValue() === null ? 1 : other();
    arktest.assertEQ(value, 1);
    arktest.assertEQ(calls, 1);
    arktest.assertEQ(defer(7)(), 7);
    arktest.assertEQ(calls, 2);
}
