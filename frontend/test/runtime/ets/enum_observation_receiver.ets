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

class Empty extends BaseEnum<string> {
    calls: int = 0;
    constructor() { super("", "Empty"); }
    override valueOf(): string {
        this.calls++;
        return "visible";
    }
}

function check(x: BaseEnum<string>, other: BaseEnum<string>) {
    arktest.assertTrue(!!x);
    arktest.assertEQ(typeof x, "object");
    arktest.assertFalse(x == "");
    arktest.assertFalse("visible" === x);
    arktest.assertFalse(x == other);
}

function main() {
    const x = new Empty();
    check(x, new Empty());
    arktest.assertEQ(x.calls, 0);
    arktest.assertEQ(x.valueOf(), "visible");
    arktest.assertEQ(x.calls, 1);
}
