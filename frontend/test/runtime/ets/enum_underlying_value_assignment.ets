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

enum Text { A = 'a', B = 'b' }
enum Count { A = 7, B = 9 }

function text(value: Text): string { return value; }
function numeric(value: Count): Numeric { return value; }
function numericUnion(value: Count): int | long { return value; }

function main(): void {
    arktest.assertEQ(text(Text.A), 'a');
    arktest.assertEQ(text(Text.B), 'b');
    arktest.assertEQ(numeric(Count.A).toInt(), 7);
    arktest.assertEQ(numeric(Count.B).toInt(), 9);
    arktest.assertEQ(numericUnion(Count.A), 7);
    arktest.assertEQ(numericUnion(Count.B), 9);
}
