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

function testUndefined<T>(value: undefined): boolean {
    return value instanceof /* @@ test */T;
}
function assertUndefined<T>(): T {
    return /* @@ assertion */undefined as T;
}
function testNonNullBound<T extends Object>(value: undefined): boolean {
    return value instanceof /* @@ bound */T;
}
/* @@@ test Error Semantic error ESE18871: Cannot check for an instance of erased type 'T'. */
/* @@@ assertion Warning Warning W369037: Unchecked cast from 'undefined' to 'T'. */

function testNonNull<T>(x: T): boolean { return x instanceof /* @@ nonnull */NonNullable<T>; }
/* @@@ nonnull Error Semantic error ESE18871: Cannot check for an instance of erased type 'NonNullable<T>'. */
/* @@@ bound Error Semantic error ESE18871: Cannot check for an instance of erased type 'T'. */
