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

function check(x: Any, y: Any, expected: boolean) {
    const matched = x === y;
    arktest.assertEQ(matched, expected);
    if (x instanceof long && y instanceof double) {
        arktest.assertEQ(x == y, expected);
        arktest.assertEQ(y === x ? 1 : 0, expected ? 1 : 0);
        arktest.assertEQ(matched && x !== y, false);
        return;
    }
    throw new Error();
}

function main() {
    check(9007199254740993, 9007199254740992.0, false);
    check(9007199254740992, 9007199254740992.0, true);
}
