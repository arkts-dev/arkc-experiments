/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

import { Coroutine } from "arkruntime";
import { CoroutineExtras } from "arkruntime/debug";

let workerId = -1;
let counter = 0;

function setWorkerId(eworkerId: int)
{
    workerId = eworkerId;
}

function checkWorkerId(): boolean
{
    return CoroutineExtras.getWorkerId() == workerId;
}

// CallMethod
function call() {
    return checkWorkerId();
}

// AsyncCallMethod
function asyncCall(): boolean {
    let l = async (): Promise<boolean> => {
        return Promise.resolve(call());
    }
    return waitForCompletion(l);
}

// LaunchCallMethod
function launchCall(): boolean {
    const shared = waitForCompletion(() => launch(() => !checkWorkerId()));
    return shared && checkWorkerId();
}

// ConcurrentWorkerAndRuntimeDestroy
const mainEvent = new PromiseWithResolvers<void>();
const attachedEvent = new PromiseWithResolvers<void>();

function mainRoutine(): void {
    launch(async () => {
        await attachedEvent.promise;
        mainEvent.resolve(undefined);
    });
}

function eWorkerRoutine(): boolean {
    attachedEvent.resolve(undefined);
    waitForCompletion(() => mainEvent.promise);
    return checkWorkerId();
}

function scheduleACoroutine(): boolean {
    counter = 0;
    setTimeout(() => { counter += 5; }, 0);
    Coroutine.Schedule();
    return counter == 5 && call();
}

async function asyncAdd(a: int): Promise<void> {
    counter += await Promise.resolve(a);
}

function scheduleAJCoroutine(): boolean {
    counter = 0;
    asyncAdd(6);
    Coroutine.Schedule();
    return counter == 6 && call();
}

function recursiveLaunch(): boolean {
    const shared = waitForCompletion(() => launch(() => launch(() => !checkWorkerId())));
    return shared && checkWorkerId();
}

async function callAsync(): Promise<boolean> {
    return await Promise.resolve(checkWorkerId());
}

function recursiveAsync(): boolean {
    return waitForCompletion(async () => await callAsync());
}

function testJobLimit(): boolean {
    // Hold each submitted job until the configured limit is reached, even on a busy pool.
    const gate = new PromiseWithResolvers<void>();
    try {
        for (let i = 0; i < 257; i++) {
            launch(() => { gate.promise.awaitSync(); });
        }
        return false;
    } catch (e) {
        return e instanceof CoroutinesLimitExceedError;
    } finally {
        gate.resolve(undefined);
    }
}

function test_stack_overflow(): boolean {
    return waitForCompletion<boolean>(async (): Promise<boolean> => {
        try {
            await launch(coro_stack_overflow);
            console.println("No exceptions thrown by coro_stack_overflow() but should be!");
            return false;
        } catch (e) {
            if (!(e instanceof StackOverflowError)) {
                console.println("Expected StackOverflowError but another exception has been thrown!");
                return false;
            }
            return true;
        }
    });
}

function stack_eater(): void {
    stack_eater();
}

function coro_stack_overflow(): Object | null {
    stack_eater();
    return null;
}

function coro_error(): Object {
    throw new Error();
}

function test_error(): boolean {
    return waitForCompletion<boolean>(async (): Promise<boolean> => {
        try {
            let res = launch(coro_error);
            await res;
            console.println("No exceptions thrown by coro_error() but should be!");
            return false;
        } catch (e) {
            if (!(e instanceof Error)) {
                console.println("Expected Error but another exception has been thrown!");
                return false;
            }
            return true;
        }
    });
}

// throw exceptions
function throwExceptions(): boolean {
    if (!test_stack_overflow()) {
        return false;
    }
    if (!test_error()) {
        return false;
    }
    return true;
}

let e2m: containers.LinkedBlockingQueue<boolean> = new containers.LinkedBlockingQueue<boolean>();
let m2e: containers.LinkedBlockingQueue<boolean> = new containers.LinkedBlockingQueue<boolean>();

function EACoroutineSendToMain(): boolean {
    e2m.push(true);
    return m2e.pop();
}

function mainSendToEACoroutine(){
    if (e2m.pop()) {
        m2e.push(true);
    }
}
