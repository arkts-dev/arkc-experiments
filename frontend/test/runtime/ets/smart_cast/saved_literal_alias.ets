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

type Alpha = string;
type Marker = Alpha;
type Choice = Alpha | int | null;

function direct(value: Choice, marker: Marker): Alpha | undefined {
    if (marker === value) { return value; }
    return undefined;
}

function saved(value: Choice, marker: Marker): Alpha | undefined {
    const equal = marker === value;
    if (equal) { return value; }
    return undefined;
}

function marker(): Alpha { return "alpha"; }
function missing(): undefined { return undefined; }

function savedCall(value: Choice): Alpha | undefined {
    const equal = value === marker();
    return equal ? value : undefined;
}

function savedUndefined(value: string | undefined): string {
    const present = value !== missing();
    return present ? value : "absent";
}

function main() {
    arktest.assertTrue(savedCall("beta") === undefined);
    arktest.assertEQ(savedCall("alpha"), "alpha");
    arktest.assertEQ(savedUndefined("present"), "present");
    arktest.assertEQ(savedUndefined(undefined), "absent");
    arktest.assertEQ(direct("alpha", "alpha"), "alpha");
    arktest.assertEQ(saved("alpha", "alpha"), "alpha");
    arktest.assertTrue(saved("beta", "alpha") === undefined);
    arktest.assertTrue(saved(null, "alpha") === undefined);
    arktest.assertTrue(saved(1, "alpha") === undefined);
}
