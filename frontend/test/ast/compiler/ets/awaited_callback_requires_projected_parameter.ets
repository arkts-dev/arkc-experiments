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

function rejectProjected<T>(value: Awaited<T>, consume: (item: T) => void): void {
    /* @@ directCall */consume(/* @@ directArgument */value);
}
function rejectOptionalProjected<T>(value: Awaited<T> | undefined,
                                     consume: (item: T | undefined) => void): void {
    /* @@ optionalCall */consume(/* @@ optionalArgument */value);
}
function acceptProjected<T>(value: Awaited<T> | undefined,
                             consume: (item: Awaited<T> | undefined) => void): void {
    consume(value);
}

/* @@@ directCall Error Semantic error ESE0127: No matching call signature for (Awaited<T>) */
/* @@@ directArgument Error Semantic error ESE0046: Type 'Awaited<T>' is not compatible with type 'T' at index 1 */
/* @@@ optionalCall Error Semantic error ESE0127: No matching call signature for (Awaited<T>|undefined) */
/* @@@ optionalArgument Error Semantic error ESE0046: Type 'Awaited<T>|undefined' is not compatible with type 'T|undefined' at index 1 */
