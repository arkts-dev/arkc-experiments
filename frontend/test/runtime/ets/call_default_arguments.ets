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

function choose<T extends U = string, U = Object>(value?: U): U | undefined { return value; }

class First {
    choose<T extends U = string, U = Object>(value?: U): U | undefined { return value; }
}
class Second {
    choose<T extends U = string, U = Object>(value?: U): U | undefined { return value; }
}

function tag(value: string | undefined): int { return 1; }
function tag(value: Object | undefined): int { return 2; }

function throughUnion(receiver: First | Second, text: string): void {
    arktest.assertEQ(tag(receiver.choose()), 2);
    arktest.assertEQ(tag(receiver.choose<string>()), 2);
    arktest.assertEQ(tag(receiver.choose(text)), 1);
}

function main(): void {
    arktest.assertEQ(tag(choose()), 2);
    arktest.assertEQ(tag(choose<string>()), 2);
    checkInferred("text");
    throughUnion(new First(), "text");
    throughUnion(new Second(), "text");
}

function checkInferred(text: string): void {
    arktest.assertEQ(tag(choose(text)), 1);
}
