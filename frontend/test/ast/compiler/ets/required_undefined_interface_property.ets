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

/* @@@ classDirect Error Semantic error ESE0188: 'Missing' must implement the getter for property 'value' from 'Explicit'. */
/* @@@ classAlias Error Semantic error ESE0188: 'MissingAlias' must implement the getter for property 'value' from 'Aliased'. */
/* @@@ classGeneric Error Semantic error ESE0188: 'MissingGeneric' must implement the getter for property 'value' from 'Generic'. */
/* @@@ direct Error Semantic error ESE0400: The object literal is missing required property 'value' of 'Explicit'. */
/* @@@ alias Error Semantic error ESE0400: The object literal is missing required property 'value' of 'Aliased'. */
/* @@@ generic Error Semantic error ESE0400: The object literal is missing required property 'value' of 'Generic<String|undefined>'. */
/* @@@ derived Error Semantic error ESE0401: The object literal is missing property 'value' inherited from 'Explicit' by 'Derived'. */
/* @@@ union Error Semantic error ESE0063: Expected an object type for this object literal, got 'Derived|Other'. */
/* @@@ object Error Semantic error ESE0400: The object literal is missing required property 'field' of 'Provided'. */
/* @@@ nullable Error Semantic error ESE0400: The object literal is missing required property 'field' of 'Nullable'. */
/* @@@ getterOnly Error Semantic error ESE0189: 'GetterOnly' must implement the setter for property 'value' from 'Explicit'. */
/* @@@ setterOnly Error Semantic error ESE0188: 'SetterOnly' must implement the getter for property 'value' from 'Explicit'. */
