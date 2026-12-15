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

class Action extends BaseEnum<string> implements Function {
    constructor() { super("", "Run"); }
    unsafeCall(...args: FixedArray<Any>): Any { return args.length; }
}

function callable(x: Any): Function | undefined {
    if (typeof x === "function") { return x; }
    return undefined;
}

function label(x: Function | string): string {
    if (typeof x === "string") { return x; }
    return "callable";
}

function main() {
    const action = new Action();
    arktest.assertTrue(callable(action) === action);
    arktest.assertTrue(callable(() => 1) instanceof Function);
    arktest.assertTrue(callable("") === undefined);
    arktest.assertEQ(label(action), "callable");
    arktest.assertEQ(label("text"), "text");
}
