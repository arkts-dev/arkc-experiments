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

class UnknownAwaited<T> {
    readonly /* @@ awaitedField */value: Awaited<T>;
}
class UnknownNonNullable<T> {
    readonly /* @@ nonnullableField */value: NonNullable<T>;
}

function uninitializedUtility<T extends Object>(): Awaited<T> {
    let local: Awaited<T>;
    return /* @@ local */local;
}
/* @@@ local Error Semantic error ESE0375: Variable 'local' is used before being assigned. */
/* @@@ awaitedField Error Semantic error ESE0280: Property 'value' might not have been initialized. */
/* @@@ nonnullableField Error Semantic error ESE0280: Property 'value' might not have been initialized. */

// An upper bound permitting undefined cannot supply an unknown union's default.
class UnknownNullAlternative<T> {
    /* @@ nullAlternative */value: T | null;
}
class UnknownTextAlternative<T> {
    /* @@ textAlternative */value: T | string;
}
/* @@@ nullAlternative Error Semantic error ESE0280: Property 'value' might not have been initialized. */
/* @@@ textAlternative Error Semantic error ESE0280: Property 'value' might not have been initialized. */
