/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

let reads = 0;

function read(text: string): string {
    reads++;
    return text;
}

function classify(text: string): int {
    const value = `#${read(text)}`;
    const ok = value === "#ok";
    const other = value === "#other";
    if (ok) { return 1; }
    if (other) { return 2; }
    return 3;
}

function main(): void {
    arktest.assertEQ(classify("ok"), 1);
    arktest.assertEQ(classify("other"), 2);
    arktest.assertEQ(classify("unknown"), 3);
    arktest.assertEQ(reads, 3);
}
