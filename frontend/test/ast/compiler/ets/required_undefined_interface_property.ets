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

type MaybeText = string | undefined;
interface Explicit { value: string | undefined; }
interface Aliased { value: MaybeText; }
interface Generic<T> { value: T; }
interface Derived extends Explicit {}
interface Other { other: int; }
interface Provided { field: Object | undefined; }
interface Nullable { field: Object | undefined | null; }

class Missing implements Explicit /* @@ classDirect */{}
class MissingAlias implements Aliased /* @@ classAlias */{}
class MissingGeneric implements Generic<MaybeText> /* @@ classGeneric */{}

class GetterOnly implements Explicit /* @@ getterOnly */{
    get value(): string | undefined { return undefined; }
}

class SetterOnly implements Explicit /* @@ setterOnly */{
    set value(v: string | undefined) {}
}

interface Readable { readonly value: string | undefined; }
class Reader implements Readable {
    get value(): string | undefined { return undefined; }
}

function omitted(): void {
    const provided: Provided = /* @@ object */{};
    const nullable: Nullable = /* @@ nullable */{};
    const direct: Explicit = /* @@ direct */{};
    const alias: Aliased = /* @@ alias */{};
    const generic: Generic<MaybeText> = /* @@ generic */{};
    const inherited: Derived = /* @@ derived */{};
    const union: Derived | Other = /* @@ union */{};
}

function supplied(): void {
    const direct: Explicit = { value: undefined };
    const alias: Aliased = { value: undefined };
    const generic: Generic<MaybeText> = { value: undefined };
    const inherited: Derived = { value: undefined };
    const union: Derived | Other = { value: undefined };
}

/* @@@ classDirect Error Semantic error ESE0188: Missing is not abstract and does not implement getter for value property in Explicit */
/* @@@ classAlias Error Semantic error ESE0188: MissingAlias is not abstract and does not implement getter for value property in Aliased */
/* @@@ classGeneric Error Semantic error ESE0188: MissingGeneric is not abstract and does not implement getter for value property in Generic */
/* @@@ direct Error Semantic error ESE0400: Non-optional property 'value' in type 'Explicit' is missing in object literal. */
/* @@@ alias Error Semantic error ESE0400: Non-optional property 'value' in type 'Aliased' is missing in object literal. */
/* @@@ generic Error Semantic error ESE0400: Non-optional property 'value' in type 'Generic<String|undefined>' is missing in object literal. */
/* @@@ derived Error Semantic error ESE0401: Non-optional property 'value' in super type 'Explicit' of type 'Derived' is missing in object literal. */
/* @@@ union Error Semantic error ESE0063: Target type for class composite needs to be an object type, found 'Derived|Other' */
/* @@@ object Error Semantic error ESE0400: Non-optional property 'field' in type 'Provided' is missing in object literal. */
/* @@@ nullable Error Semantic error ESE0400: Non-optional property 'field' in type 'Nullable' is missing in object literal. */
/* @@@ getterOnly Error Semantic error ESE0189: GetterOnly is not abstract and does not implement setter for value property in Explicit */
/* @@@ setterOnly Error Semantic error ESE0188: SetterOnly is not abstract and does not implement getter for value property in Explicit */
