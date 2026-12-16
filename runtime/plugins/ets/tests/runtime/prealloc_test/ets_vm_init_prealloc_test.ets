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

import { GC } from "arkruntime";

class Link {
    readonly previous: Object;

    constructor(previous: Object) {
        this.previous = previous;
    }
}

function fillHeap(arr: Object[]): void {
    // A large allocation can fail while there is still space for a fresh error.
    // Keep a chain of small allocations live until even the error needs the reserve.
    while (true) {
        arr[0] = new Link(arr[0]);
    }
}

function compareErrorObjects(
    error: Error,
    expectedErrorName: string,
    expectedErrorMsg: string,
    expectedErrorStack: string
): boolean
{
    if (error.name !== expectedErrorName) {
        console.log(`Expected '${expectedErrorName}' error name, actual '${error.name}'`);
        return false;
    }

    if (error.message !== expectedErrorMsg) {
        console.log(`Expected '${expectedErrorMsg}' error message, actual '${error.message}'`);
        return false;
    }

    if (error.stack !== expectedErrorStack) {
        console.log(`Expected '${expectedErrorStack}' error stack, but actual '${error.stack}'`);
        return false;
    }

    let expectedErrorToString = error.name + ((error.name !== "" && error.message)? ": " + error.message: error.message);
    if (error.toString() !== expectedErrorToString) {
        console.log(`Expected '${expectedErrorToString}' error stack, but actual '${error.toString()}'`);
        return false;
    }

    return true;
}

function testThrowingPreallocOOMObjectSuite(): Error
{
    const arr: Object[] = [new Object()];

    let error: Error;
    try {
        fillHeap(arr);
    } catch(e) {
        if (e instanceof OutOfMemoryError){
            return e;
        }
    }

    return new Error();
}

function testThrowingPreallocOOMObject(
    expectedErrorName: string,
    expectedErrorMsg: string,
    expectedErrorStack: string
): boolean
{
    let error = testThrowingPreallocOOMObjectSuite();

    GC.startGC(GC.Cause.FULL);

    return compareErrorObjects(error, expectedErrorName, expectedErrorMsg, expectedErrorStack);
}

function testThrowingPreallocOOMObjectTwiceSuite(): Error
{
    const arr: Object[] = [new Object()];

    let error: Error = new Error("testThrowingPreallocOOMObjectTwiceSuite failed");
    try {
        fillHeap(arr);
    } catch(e) {
        if (!(e instanceof OutOfMemoryError)) {
            throw e;
        }
    }

    try {
        // Try to allocate more memory to get one more OOM
        fillHeap(arr);
    } catch(e) {
        if (e instanceof OutOfMemoryError){
            error = e;
        }
    }

    return error;
}

function testThrowingPreallocOOMObjectTwice(
    expectedErrorName: string,
    expectedErrorMsg: string,
    expectedErrorStack: string
): boolean
{
    let error = testThrowingPreallocOOMObjectTwiceSuite();

    GC.startGC(GC.Cause.FULL);

    return compareErrorObjects(error, expectedErrorName, expectedErrorMsg, expectedErrorStack);
}
