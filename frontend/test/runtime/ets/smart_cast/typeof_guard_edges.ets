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

function value(x: Any): string {
    if (!(typeof x === "string")) { return "other"; }
    return x;
}

function classify(x: Any): int {
    const isText = typeof x == "string";
    if (isText) {
        if (x === "yes") { return 1; }
        return x.length;
    }
    return 0;
}

function main() {
    arktest.assertEQ(value("abc"), "abc");
    arktest.assertEQ(value(null), "other");
    arktest.assertEQ(classify("yes"), 1);
    arktest.assertEQ(classify("no"), 2);
    arktest.assertEQ(classify(1), 0);
}
