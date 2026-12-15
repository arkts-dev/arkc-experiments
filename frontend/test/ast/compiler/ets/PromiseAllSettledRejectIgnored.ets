/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

class Fulfill implements PromiseLike<string> {
    then<U, E>(onFulfill?: (value: string) => U | PromiseLike<U>, _?:
            (error: Error) => E | PromiseLike<E>): PromiseLike<Awaited<U|E>> {
        return Promise.resolve<U>(onFulfill!('abc'));
    }
}

class Reject implements PromiseLike<string> {
    then<U, E>(onFulfilled?: (value: string) => U | PromiseLike<U>, onRejected?:
            (error: Error) => E | PromiseLike<E>): PromiseLike<Awaited<U|E>> {
        onFulfilled!('def');
        return Promise.reject<E>(onRejected!(new Error('xyz')) as Error);
    }
}

let thenable: PromiseLike<string>[] = [new Fulfill(), new Reject()];
Promise.allSettled(thenable).then<void, void>((values: PromiseSettledResult<string>[]): void => {
    if (values.length != 2) {
        console.log('Test failed. Expected a string array of length 2 but got length ' + values.length + '.');
        return;
    }
    if (values[0].status != PromiseStatus.fulfilled || values[1].status != PromiseStatus.fulfilled) {
        console.log('Test failed. Expected all elements has status \'fulfilled\'.');
        return;
    }
    let v: string = (values[0] as PromiseFulfilledResult<string>).value;
    if (v != 'abc') {
        console.log('Test failed. Expected the first elements has value \'abc\' but got ' + v + '.');
        return;
    }
    v = (values[1] as PromiseFulfilledResult<string>).value;
    if (v != 'def') {
        console.log('Test failed. Expected the first elements has value \'abc\' but got ' + v + '.');
        return;
    }
    console.log('Test passed.');
}, (error: Error): void => {
    console.log('Test failed. The promise should not be rejected.');
}).catch((e: Error): void => {
    console.log('Test failed: ' + e);
});
/* @@? 37:9 Warning Warning W73227: Narrow the union receiver before accessing this property. */
/* @@? 37:56 Warning Warning W73227: Narrow the union receiver before accessing this property. */
/* @@? 41:22 Warning Warning W369037: Unchecked cast from 'PromiseFulfilledResult<String>|PromiseRejectedResult' to 'PromiseFulfilledResult<String>'. */
/* @@? 46:10 Warning Warning W369037: Unchecked cast from 'PromiseFulfilledResult<String>|PromiseRejectedResult' to 'PromiseFulfilledResult<String>'. */
