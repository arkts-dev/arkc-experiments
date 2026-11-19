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

enum ConstructedLong: long { First = 9007199254740993, Second = 9007199254740994 }
enum ConstructedString: string { First = "first", Second = "second" }
function readLong(value: ConstructedLong): long { return value.valueOf(); }
function readString(value: ConstructedString): string { return value.valueOf(); }
function main(): void {
    arktest.assertEQ(readLong(ConstructedLong.First), 9007199254740993 as long);
    arktest.assertEQ(ConstructedLong.Second.getOrdinal(), 1);
    arktest.assertEQ(ConstructedLong.getValueOf("Second"), ConstructedLong.Second);
    arktest.assertEQ(readString(ConstructedString.Second), "second");
    arktest.assertEQ(ConstructedString.First.getName(), "First");
    arktest.assertEQ(ConstructedString.getValueOf("Second").getOrdinal(), 1);
}
