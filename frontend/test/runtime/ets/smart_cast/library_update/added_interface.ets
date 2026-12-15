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

/*---
files: ['./updated/types.ets']
---*/

// Compile against the original hierarchy and load the replacement at runtime.
import { Action, Callback } from "./original/types";

final class Local implements Callback {
    unsafeCall(...args: FixedArray<Any>): Any { return args.length; }
}

function inherited(x: Local): int {
    return x instanceof Function ? 1 : 0;
}

function check(x: Action) {
    arktest.assertTrue(x instanceof Function);
    arktest.assertEQ(x instanceof Function ? 1 : 0, 1);
    const matches = x instanceof Function;
    arktest.assertEQ(matches ? 1 : 0, 1);
    arktest.assertEQ(typeof x, "function");
    arktest.assertEQ(typeof x === "function" ? 1 : 0, 1);
    arktest.assertTrue(!!x);
    arktest.assertFalse(x == 0);
}

function main() {
    check(new Action());
    arktest.assertEQ(inherited(new Local()), 1);
}
