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

function unguarded<T extends Object>(value: Awaited<T>): Object {
    return /* @@ result */value;
}

async function observe(input: Object): Promise<void> {
    const value: Object = /* @@ assignment */await input;
}

function nonNull<T extends Object>(value: Awaited<T>, other: Object): Object {
    if (value != null) { return /* @@ nonnull */value; }
    return other;
}

/* @@@ result Error Semantic error ESE0091: Type 'Awaited<T>' is not compatible with the enclosing method's return type 'Object' */
/* @@@ assignment Error Semantic error ESE0318: Type 'Awaited<Object>' cannot be assigned to type 'Object' */
/* @@@ nonnull Error Semantic error ESE0091: Type 'NonNullable<Awaited<T>>' is not compatible with the enclosing method's return type 'Object' */
