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

type Maybe = "yes" | "no" | null | undefined;
type Present<T> = NonNullable<T>;
type Empty = NonNullable<null | undefined>;

function fail(): Empty { throw new Error(); }

function presentAfterCall(x: string | undefined): string {
    if (x === undefined) { fail(); }
    return x;
}

function withoutYes<T extends Maybe>(x: Present<T>): "no" {
    if (x === "yes") { return "no"; }
    return x;
}

function throughCopy<T>(x: T | undefined): NonNullable<T> {
    const copy = x;
    if (x == null) { throw new Error(); }
    return copy;
}

function main() {
    arktest.assertEQ(presentAfterCall("present"), "present");
    arktest.assertEQ(withoutYes<Maybe>("yes"), "no");
    arktest.assertEQ(withoutYes<Maybe>("no"), "no");
    arktest.assertEQ(throughCopy<string>("kept"), "kept");
}
