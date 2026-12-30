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

/* @@@ timeoutArg Error Semantic error ESE0046: Argument 1 has type 'String'. Expected 'Function'. */
/* @@@ intervalArg Error Semantic error ESE0046: Argument 1 has type 'String'. Expected 'Function'. */
/* @@@ named Error Semantic error ESE0143: Cannot resolve name 'AsyncLock'. */

function checkSubmission(): void {
    const value = (): int => 1;
    launch<string>(value);
    postToMain<string>(value);
    new Thread(value);
    const asyncAction = async (): Promise<void> => {};
    new Thread(asyncAction);
}

/* @@? 35:20 Error Semantic error ESE0046: Argument 1 has type '(() => Int)'. Expected '(() => PromiseLike<String>|String)'. */
/* @@? 36:24 Error Semantic error ESE0046: Argument 1 has type '(() => Int)'. Expected '(() => PromiseLike<String>|String)'. */
/* @@? 37:16 Error Semantic error ESE0046: Argument 1 has type '(() => Int)'. Expected '(() => undefined)'. */
/* @@? 39:16 Error Semantic error ESE0046: Argument 1 has type '(() => Promise<undefined>)'. Expected '(() => undefined)'. */
