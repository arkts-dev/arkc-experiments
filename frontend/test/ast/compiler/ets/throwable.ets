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

function invalidThrow(value: Object): void {
    /* @@ invalid */throw value;
}

function catchType(): Error {
    try {
        throw new Error();
    } catch (e) {
        return /* @@ caught */e;
    }
}

function badCause(value: Throwable): void {
    const options: ErrorOptions = {cause: /* @@ option */"input"};
    value.cause = /* @@ cause */"input";
}

function narrowCallbacks(value: Promise<int>): void {
    /* @@ call */value.catch<int>(/* @@ reject */(e: Error) => 0);
    /* @@ check */arktest.expectThrow(() => { throw new Exception(); }, /* @@ predicate */(e: Error) => true);
}

class OnlyErrors<T extends Error> {}
function invalidBound(x: OnlyErrors/* @@ bound */<NullPointerError>): void {}

/* @@@ invalid Error Semantic error ESE0205: Cannot throw a value of type 'Object'. Expected 'Throwable'. */
/* @@@ caught Error Semantic error ESE0091: Type 'Throwable' is not compatible with the enclosing method's return type 'Error' */
/* @@@ option Error Semantic error ESE0319: Type 'String' is not compatible with type 'Throwable|undefined' at property 'cause' */
/* @@@ cause Error Semantic error ESE0318: Type 'String' cannot be assigned to type 'Throwable|undefined' */
/* @@@ call Error Semantic error ESE0127: No matching call signature for catch(((p1: Error) => Int)) */
/* @@@ reject Error Semantic error ESE0046: Type '((p1: Error) => Int)' is not compatible with type '(((p1: Throwable) => PromiseLike<Int>|Int))|undefined' at index 1 */
/* @@@ check Error Semantic error ESE0127: No matching call signature for expectThrow((() => never), ((p1: Error) => Boolean)) */
/* @@@ predicate Error Semantic error ESE0046: Type '((p1: Error) => Boolean)' is not compatible with type '(((p1: Throwable) => Boolean|String))|undefined' at index 2 */
/* @@@ bound Error Semantic error ESE0228: Type argument 'NullPointerError' should be a subtype of 'Error' constraint */
