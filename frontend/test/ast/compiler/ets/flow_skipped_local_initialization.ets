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

class Item {}
function skippedInitializer(value: Item | undefined, which: int): Item | undefined {
    switch (which) {
        case 0: const other = value; break;
        case 1: return /* @@ initialized */other;
    }
    return undefined;
}
function skippedDefault(which: int): Item | undefined {
    switch (which) {
        case 0: let other: Item | undefined; break;
        case 1: return /* @@ default */other;
    }
    return undefined;
}
function skippedNumber(which: int): int {
    switch (which) {
        case 0: let other: int; break;
        case 1: return /* @@ number */other;
    }
    return 0;
}
function skippedPattern(value: Item | undefined, which: int): Item | undefined {
    switch (which) {
        case 0: const [other] = [value]; break;
        case 1: return /* @@ pattern */other;
    }
    return undefined;
}
function missingGeneric<T>(): T {
    let value: T;
    return /* @@ generic */value;
}
function missingBound<T extends Item | undefined>(): T {
    let value: T;
    return /* @@ bound */value;
}
function missingPrimitiveBound<T extends short>(): T {
    let value: T;
    return /* @@ primitive */value;
}

/* @@@ initialized Error Semantic error ESE0375: Variable 'other' is used before being assigned. */
/* @@@ default Error Semantic error ESE0375: Variable 'other' is used before being assigned. */
/* @@@ number Error Semantic error ESE0375: Variable 'other' is used before being assigned. */
/* @@@ pattern Error Semantic error ESE0375: Variable 'other' is used before being assigned. */
/* @@@ generic Error Semantic error ESE0375: Variable 'value' is used before being assigned. */
/* @@@ bound Error Semantic error ESE0375: Variable 'value' is used before being assigned. */
/* @@@ primitive Error Semantic error ESE0375: Variable 'value' is used before being assigned. */
