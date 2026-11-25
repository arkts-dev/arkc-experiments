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

class Generic { f<T>(value: T): Any { return value; } }
class Integer { f<U>(value: int): Any { return value; } }
function call<T extends int>(value: Generic | Integer, input: T): Any { return value.f<T>(input); }
function main(): void {
    arktest.assertEQ(call<int>(new Generic(), 7), 7);
    arktest.assertEQ(call<int>(new Integer(), 7), 7);
}
