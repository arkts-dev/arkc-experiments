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

function produce(flag: boolean) {
    if (flag) {
        return 1;
        produce(false);
    }
    return "done";
}
function conditional(flag: boolean) {
    if (flag) { return 1; }
    return true ? "done" : conditional(true);
}
function logical(flag: boolean) {
    if (flag) { return 1; }
    const skipped = false && logical(true);
    return "done";
}
function coalescing(flag: boolean) {
    if (flag) { return 1; }
    // @SuppressWarnings("W971874")
    return "done" ?? coalescing(true);
}
function nested(flag: boolean) {
    if (flag) { return 1; }
    const callback = (): string => {
        return "done";
        nested(true);
    };
    return callback();
}
function plain(): void {}
function trailing(flag: boolean): string {
    if (flag) {
        return "done";
        plain();
        {
            arktest.assertTrue(false);
        }
    }
    return "other";
}
function main() {
    arktest.assertEQ(produce(true), 1);
    arktest.assertEQ(produce(false), "done");
    arktest.assertEQ(conditional(true), 1);
    arktest.assertEQ(conditional(false), "done");
    arktest.assertEQ(logical(true), 1);
    arktest.assertEQ(logical(false), "done");
    arktest.assertEQ(coalescing(true), 1);
    arktest.assertEQ(coalescing(false), "done");
    arktest.assertEQ(nested(true), 1);
    arktest.assertEQ(nested(false), "done");
    arktest.assertEQ(trailing(true), "done");
    arktest.assertEQ(trailing(false), "other");
}
