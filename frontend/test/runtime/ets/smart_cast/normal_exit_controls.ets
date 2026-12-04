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

function fromCatch(x: string | undefined): string {
    try {
        if (x === undefined) { throw new Error(); }
    } catch (e) {
        return "absent";
    }
    return x;
}

function fromLoop(x: string | undefined, next: () => (string | undefined)): string {
    while (x === undefined) { x = next(); }
    return x;
}

function fromSwitch(x: "a" | "b" | "c"): "c" {
    switch (x) {
        case "a": return "c";
        case "b": return "c";
    }
    return x;
}

function main() {
    arktest.assertEQ(fromCatch("v"), "v");
    arktest.assertEQ(fromCatch(undefined), "absent");
    arktest.assertEQ(fromLoop(undefined, () => "first"), "first");
    arktest.assertEQ(fromLoop("given", () => "next"), "given");
    arktest.assertEQ(fromSwitch("c"), "c");
}
