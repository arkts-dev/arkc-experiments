/*
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

function main(): int {
    let failures: int = 0;

    failures += test(objectToString(), "Object.toString");

    failures += test(objectToLocaleString(), "Object.toLocaleString");

    return test(failures, "All tests run");
}

function objectToString(): int  {
    let result: int = 0

    result += (new Object().toString() == "[object Object]") ? 0 : 1

    return result
}

function objectToLocaleString(): int  {
    let result: int = 0

    result += (new Object().toLocaleString() == "[object Object]") ? 0 : 1

    return result
}

function test(result: int, message: String ): int {
    if (result == 0) {
      console.log('PASSED: ' + message);
      return 0;
    }
    console.log('FAILED: ' + message);
    return 1;
}
