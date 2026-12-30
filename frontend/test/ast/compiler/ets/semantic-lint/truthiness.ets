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

class Item { value: int = 0; }
type MaybeItem = Item | undefined;

function presence(item: MaybeItem, xs: int[] | undefined, callback: (() => int) | undefined): int {
    if (item) { return item.value; }
    if (!xs) {
        const missing: undefined = xs;
        return 0;
    }
    return callback ? callback() : xs.length;
}

function bounded<T extends MaybeItem>(item: T): boolean {
    return !item;
}

function literal(name: string | undefined): int {
    return /* @@ name */name ? 1 : 0;
}

function narrowed(item: Item | null | undefined): int {
    if (item === null) { return 0; }
    return item ? item.value : 0;
}

function alternatives(n: int | undefined, s: string | undefined, flag: boolean | undefined,
                      item: Item | null | undefined, value: Object | undefined): void {
    if (/* @@ zero */n) {}
    if (!/* @@ empty */s) {}
    if (/* @@ flag */flag) {}
    if (/* @@ nullable */item) {}
    if (/* @@ boxed */value) {}
}

/* @@@ zero Warning Warning W65467: This condition relies on an implicit conversion to boolean. Write an explicit test. */
/* @@@ empty Warning Warning W65467: This condition relies on an implicit conversion to boolean. Write an explicit test. */
/* @@@ flag Warning Warning W65467: This condition relies on an implicit conversion to boolean. Write an explicit test. */
/* @@@ nullable Warning Warning W65467: This condition relies on an implicit conversion to boolean. Write an explicit test. */
/* @@@ boxed Warning Warning W65467: This condition relies on an implicit conversion to boolean. Write an explicit test. */
/* @@@ name Warning Warning W65467: This condition relies on an implicit conversion to boolean. Write an explicit test. */
