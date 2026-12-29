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

function schedule(callback: () => void): void {
    setTimeout(callback, 10);
    setInterval(callback, 10);
    setTimeout(/* @@ timeoutArg */"tick", 10);
    setInterval(/* @@ intervalArg */"tick", 10);
}

function locks(): void {
    new Mutex();
    new AsyncMutex();
    /* @@ named */AsyncLock.request("shared");
}

/* @@@ timeoutArg Error Semantic error ESE0046: Type 'String' is not compatible with type 'Function' at index 1 */
/* @@@ intervalArg Error Semantic error ESE0046: Type 'String' is not compatible with type 'Function' at index 1 */
/* @@@ named Error Semantic error ESE0143: Unresolved reference AsyncLock */

function checkSubmission(): void {
    const value = (): int => 1;
    launch<string>(value);
    postToMain<string>(value);
    new Thread(value);
    const asyncAction = async (): Promise<void> => {};
    new Thread(asyncAction);
}

/* @@? 35:20 Error Semantic error ESE0046: Type '(() => Int)' is not compatible with type '(() => PromiseLike<String>|String)' at index 1 */
/* @@? 36:24 Error Semantic error ESE0046: Type '(() => Int)' is not compatible with type '(() => PromiseLike<String>|String)' at index 1 */
/* @@? 37:16 Error Semantic error ESE0046: Type '(() => Int)' is not compatible with type '(() => undefined)' at index 1 */
/* @@? 39:16 Error Semantic error ESE0046: Type '(() => Promise<undefined>)' is not compatible with type '(() => undefined)' at index 1 */
