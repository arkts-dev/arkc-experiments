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

enum Code { Zero = 0 }
enum Token { Empty = "" }

function tag<T>(value: T): string {
    return typeof value;
}

function check(code: Code, token: Token): void {
    arktest.assertEQ(tag<Any>(code.valueOf()), "int");
    arktest.assertEQ(tag<Any>(token.valueOf()), "string");
    arktest.assertEQ(tag<Object>(code), "object");
    arktest.assertEQ(tag<BaseEnum<string>>(token), "object");
    arktest.assertEQ(typeof code, "object");
    arktest.assertEQ(typeof token, "object");
}

function main() {
    check(Code.Zero, Token.Empty);
}
