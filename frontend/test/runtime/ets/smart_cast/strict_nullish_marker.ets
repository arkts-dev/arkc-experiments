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

function matched(value: string | null | undefined, marker: null | undefined): null | undefined {
    if (value === marker) { return value; }
    return undefined;
}

function sameUndefined(value: string | null | undefined, marker: null | undefined): undefined {
    if (value === marker && marker === undefined) { return value; }
    return undefined;
}

type Maybe = string | null | undefined;

function chain(a: Maybe, b: Maybe, c: Maybe, d: Maybe): string | undefined {
    if (a === b && c === d && b === c && d === "yes") { return a; }
    return undefined;
}

function main() {
    arktest.assertTrue(matched(null, null) === null);
    arktest.assertTrue(matched(null, undefined) === undefined);
    arktest.assertTrue(matched("a", null) === undefined);
    arktest.assertTrue(sameUndefined(undefined, undefined) === undefined);
    arktest.assertEQ(chain("yes", "yes", "yes", "yes"), "yes");
    arktest.assertTrue(chain("no", "yes", "yes", "yes") === undefined);
}
