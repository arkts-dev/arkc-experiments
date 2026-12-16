/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

function getFuncWithArgsZero(func: (() => void) | (() => Promise<void>)) {
    return new Promise<void>(async (resolve: (value: PromiseLike<void>) => void) => {
        await (func as () => Promise<void>)();
        resolve(Promise.resolve());
    });
}

/* @@? 17:12 Error Semantic error ESE0127: No matching construct signature for std.core.Promise(((p1: ((p1: PromiseLike<undefined>) => undefined), p2: ((p1: Error) => undefined)) => Promise<undefined>)) */
/* @@? 17:36 Error Semantic error ESE0046: Type '((p1: ((p1: PromiseLike<undefined>) => undefined), p2: ((p1: Error) => undefined)) => Promise<undefined>)' is not compatible with type '((p1: ((p1: PromiseLike<undefined>|undefined) => undefined), p2: ((p1: Error) => undefined)) => undefined)' at index 1 */
/* @@? 18:16 Warning Warning W369037: Unchecked cast from '((() => undefined))|((() => Promise<undefined>))' to '(() => Promise<undefined>)'. */
