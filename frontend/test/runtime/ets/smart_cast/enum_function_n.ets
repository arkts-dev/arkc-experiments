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

import { FunctionN } from "arkruntime";

type Action = (a: int, b: int, c: int, d: int, e: int, f: int, g: int, h: int, i: int,
               j: int, k: int, l: int, m: int, n: int, o: int, p: int, q: int) => int;

class Empty extends BaseEnum<string> implements FunctionN<int> {
    constructor() { super("", "Empty"); }
    get arity(): int { return 17; }
    invoke(args: FixedArray<Any>): int { return args.length; }
    unsafeCall(...args: FixedArray<Any>): Any { return args.length; }
}

function check(action: Action) {
    arktest.assertEQ(action(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17), 17);
    arktest.assertEQ(typeof action, "function");
    arktest.assertTrue(!!action);
    arktest.assertFalse(action == "");
}

function main() {
    check(new Empty() as Action);
}
