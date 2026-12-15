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

enum Token { Start = "go" }
type Input = Token | string | undefined;

function narrow<T extends Input>(x: NonNullable<T>): string {
    if (x == "go") { return x; }
    return "other";
}

function byTag<T extends Input>(x: T): Token | undefined {
    const isText = typeof x === "string";
    if (isText) { return undefined; }
    return x;
}

function main() {
    arktest.assertEQ(narrow<Input>(Token.Start), "other");
    arktest.assertEQ(narrow<Input>("go"), "go");
    arktest.assertTrue(byTag<Input>(Token.Start) === Token.Start);
    arktest.assertTrue(byTag<Input>("go") === undefined);
    arktest.assertTrue(byTag<Input>(undefined) === undefined);
}
