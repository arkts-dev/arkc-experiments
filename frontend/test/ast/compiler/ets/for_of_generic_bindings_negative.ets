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

function unbounded<T>(values: T): void {
    for (let value of /* @@ unbounded */values) {}
}
function optional<T extends Iterable<string> | undefined>(values: T): void {
    for (let value of /* @@ optional */values) {}
}
function nonnull<T>(values: T): void {
    if (values != null) {
        for (let value of /* @@ nonnull */values) {}
    }
}
function element<T>(values: Iterable<T>): void {
    for (let /* @@ element */value: int of values) {}
}

/* @@@ unbounded Error Semantic error ESE0076: 'For-of' statement source expression is not of iterable type. */
/* @@@ optional Error Semantic error ESE0076: 'For-of' statement source expression is not of iterable type. */
/* @@@ nonnull Error Semantic error ESE0076: 'For-of' statement source expression is not of iterable type. */
/* @@@ element Error Semantic error ESE0069: Source element type 'T' is not assignable to the loop iterator type 'Int'. */
