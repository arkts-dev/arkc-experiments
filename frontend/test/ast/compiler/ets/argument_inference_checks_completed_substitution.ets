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

function apply<T, R>(transform: (value: T) => R, value: T): R {
    return transform(value);
}

function first<L, R>(left: L, right: R): L { return left; }

function main(): void {
    /* @@ missing */first(1);
    /* @@ call */apply((value): string => /* @@ result */value, 7);
}

/* @@@ call Error Semantic error ESE0127: No matching call signature for apply(((p1: Int) => String), Int) */
/* @@@ result Error Semantic error ESE0091: Type 'Int' is not compatible with the enclosing method's return type 'String' */
/* @@@ missing Error Semantic error ESE0124: Expected 2 arguments, got 1. */
/* @@@ missing Error Semantic error ESE0127: No matching call signature for first(1) */
