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

class Producer<out T> {}
class Inferred<out T> {
    /* @@ inferred */items = new Array<T>();
    explicit: /* @@ explicit */Array<T> = new Array<T>();
    readonly /* @@ contents */values = new Array<T>();
    readonly producer = new Producer<T>();
}

type Sequence<T> = ReadonlyArray<T>;
interface BadBound<out T> {
    size<U extends /* @@ bound */T>(value: U): int;
}
class BadNestedBound<out T> {
    size<U extends /* @@ nested */Sequence<T>>(value: U): int { return value.length; }
}
interface Sink<in T> {
    take<U extends T>(value: U): void;
}
class Invariant<T> { items = new Array<T>(); }

/* @@@ inferred Error Semantic error ESE0331: Type Parameter 'T' is declared as 'out' but occurs in 'invariant' position. */
/* @@@ explicit Error Semantic error ESE0331: Type Parameter 'T' is declared as 'out' but occurs in 'invariant' position. */
/* @@@ contents Error Semantic error ESE0331: Type Parameter 'T' is declared as 'out' but occurs in 'invariant' position. */
/* @@@ bound Error Semantic error ESE0333: Type Parameter 'T' is declared as 'out' but occurs in 'in' position. */
/* @@@ nested Error Semantic error ESE0333: Type Parameter 'T' is declared as 'out' but occurs in 'in' position. */
