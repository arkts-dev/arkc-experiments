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

interface First {}
interface Second extends First {}
class Token implements Second {}
interface I<T extends First> { read(value: T): int }
interface J<T extends Second> { read(value: T): int }
class Reader implements I<Token>, J<Token> {
    read(value: Token): int { return 42; }
}
function first(value: I<Token>): int { return value.read(new Token()); }
function second(value: J<Token>): int { return value.read(new Token()); }
function main() {
    arktest.assertEQ(first(new Reader()), 42);
    arktest.assertEQ(second(new Reader()), 42);
}
