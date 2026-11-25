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

// Each receiver must accept the same argument value. Generic inference must
// retain the enum type, and optional/rest syntax must not conceal conversions.
enum E { One = 1 }
class Generic { f<T>(value: T): Any { return value; } }
class Integer { f(value: int): Any { return value; } }
function inferred(value: Generic | Integer): Any { return /* @@ inferred */value.f(E.One); }
class OptionalInteger { f(value?: int): Any { return value; } }
class OptionalObject { f(value?: Object): Any { return value; } }
function optional(value: OptionalInteger | OptionalObject): Any { return /* @@ optional */value.f(E.One); }
class RestInteger { f(...values: int[]): Any { return values[0]; } }
class RestObject { f(...values: Object[]): Any { return values[0]; } }
function rest(value: RestInteger | RestObject): Any { return /* @@ rest */value.f(E.One); }
class BoundA { f<T extends string>(value: T): T { return value; } }
class BoundB { f<U extends Object>(value: U): U { return value; } }
function bound(value: BoundA | BoundB): Any { return /* @@ bound */value.f<int>(1); }

/* @@@ inferred Error Semantic error ESE0244: Member type must be the same for all union objects. */
/* @@@ optional Error Semantic error ESE0244: Member type must be the same for all union objects. */
/* @@@ rest Error Semantic error ESE0244: Member type must be the same for all union objects. */
/* @@@ bound Error Semantic error ESE0244: Member type must be the same for all union objects. */
/* @@@ bound Error Semantic error ESE0228: Type argument 'Int' should be a subtype of 'String' constraint */

class ObjectFirst {
    f(value: Object): Any { return value; }
    /* @@ shadowed */f(value: int): Any { return value; }
}
// Ordinary overload selection chooses f(Object). The union call must not skip
// it to obtain the same enum-to-integer conversion as the other receiver.
function overloadOrder(value: ObjectFirst | Integer): Any {
    return /* @@ overload_order */value.f(E.One);
}
/* @@@ overload_order Error Semantic error ESE0244: Member type must be the same for all union objects. */
/* @@@ shadowed Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(value: Int) => Any' will never be selected for a call, as the preceding entity with the signature '(value: Object) => Any' prevails. */
