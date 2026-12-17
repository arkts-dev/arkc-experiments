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

import { Coroutine, GC } from "arkruntime";
import { CoroutineExtras } from "arkruntime/debug";

let mainFinReg: FinalizationRegistry<undefined>|undefined = undefined;
let workerFinReg: FinalizationRegistry<undefined>|undefined = undefined;
let threadRegistry: FinalizationRegistry<undefined>|undefined = undefined;
let threadRegistry2: FinalizationRegistry<undefined>|undefined = undefined;

// A registry must stay on the same thread across collections. Keep the two
// test threads alive until all their registrations have been checked.
class RegistryThread {
    private readonly commands = new containers.LinkedBlockingQueue<(() => void) | undefined>(1);
    private readonly thread = new Thread(() => {
        while (true) {
            const command = this.commands.pop();
            if (command === undefined) return;
            command();
        }
    });

    start(): void {
        this.thread.start();
    }

    run(action: () => void): Promise<void> {
        return new Promise<void>((resolve, reject) => {
            this.commands.push(() => {
                try {
                    action();
                    resolve(undefined);
                } catch (error) {
                    reject(error);
                }
            });
        });
    }

    close(): void {
        this.commands.push(undefined);
        waitForCompletion(() => this.thread.join());
    }
}

const first = new RegistryThread();
const second = new RegistryThread();

function startGCWithCleanup(cause: GC.Cause) {
    GC.startGC(cause, true);
    Coroutine.Schedule();
}

class FinRegTestSuite extends arktest.ArkTestsuite {
    constructor() {
        super('FinalizationRegistrySuite');
    }

    public before() {
        mainFinReg = undefined;
        workerFinReg = undefined;
        threadRegistry = undefined;
        threadRegistry2 = undefined;
        startGCWithCleanup(GC.Cause.FULL);
    }
}

function register(finreg: FinalizationRegistry<undefined>) {
    finreg.register(new Object(), undefined);
}

function doInWorker(func: () => void): Promise<void> {
    CoroutineExtras.setSchedulingPolicy(CoroutineExtras.POLICY_NON_MAIN);
    let promise = launch() {
        func();
    };
    CoroutineExtras.setSchedulingPolicy(CoroutineExtras.POLICY_ANY);
    return promise;
}

/**
 * The test creates FinRegs in different domains, triggers GC in the main coro.
 * GC in the main coro must finalize FinRegs in the main and worker domains.
 */
async function cleanupInMainTest(): Promise<void> {
    let cleanupInMainHappened = new AtomicBoolean(false);
    let cleanupInWorkerHappened = new AtomicBoolean(false);
    let cleanupInThreadHappened = new AtomicBoolean(false);
    let cleanupCount = 0;
    let cleanupFinishedResolve: (() => void) | undefined;
    let cleanupFinished = new Promise<void>((resolve) => {
        cleanupFinishedResolve = () => { resolve(undefined); };
    });
    let onCleanup = () => {
        cleanupCount++;
        if (cleanupCount == 2) {
            cleanupFinishedResolve!();
        }
    };
    mainFinReg = new FinalizationRegistry<undefined>(() => {
        cleanupInMainHappened.store(true);
        onCleanup();
    });
    await doInWorker(() => {
        workerFinReg = new FinalizationRegistry<undefined>(() => {
            cleanupInWorkerHappened.store(true);
            onCleanup();
        });
    });
    await first.run((): void => {
        threadRegistry = new FinalizationRegistry<undefined>(() => {
            cleanupInThreadHappened.store(true);
        });
    });
    register(mainFinReg!);
    register(workerFinReg!);
    register(threadRegistry!);
    startGCWithCleanup(GC.Cause.YOUNG);
    await cleanupFinished;
    arktest.assertEQ(cleanupInMainHappened.load(), true);
    arktest.assertEQ(cleanupInWorkerHappened.load(), true);
    arktest.assertEQ(cleanupInThreadHappened.load(), false);
}

/**
 * The test creates FinRegs in different domains, triggers GC in a worker coro.
 * GC in the worker coro must finalize the FinReg in the worker domain.
 */
async function cleanupInWorkerTest(): Promise<void> {
    let cleanupInMainHappened = new AtomicBoolean(false);
    let cleanupInWorkerHappened = new AtomicBoolean(false);
    let cleanupInThreadHappened = new AtomicBoolean(false);
    mainFinReg = new FinalizationRegistry<undefined>(() => {
        cleanupInMainHappened.store(true);
    });
    let cleanupFinishedResolve: (() => void) | undefined;
    let cleanupFinished = new Promise<void>((resolve) => {
        cleanupFinishedResolve = () => { resolve(undefined); };
    });
    await doInWorker(() => {
        workerFinReg = new FinalizationRegistry<undefined>(() => {
            cleanupInWorkerHappened.store(true);
            cleanupFinishedResolve!();
        });
    });
    await first.run((): void => {
        threadRegistry = new FinalizationRegistry<undefined>(() => {
            cleanupInThreadHappened.store(true);
        });
    });
    register(mainFinReg!);
    register(workerFinReg!);
    register(threadRegistry!);
    await doInWorker(() => {
        startGCWithCleanup(GC.Cause.YOUNG);
    });
    await cleanupFinished;
    arktest.assertEQ(cleanupInMainHappened.load(), false);
    arktest.assertEQ(cleanupInWorkerHappened.load(), true);
    arktest.assertEQ(cleanupInThreadHappened.load(), false);
}

/**
 * A collection on a dedicated thread must run cleanup for its own registry.
 */
async function cleanupInThreadTest(): Promise<void> {
    let cleanupInMainHappened = new AtomicBoolean(false);
    let cleanupInWorkerHappened = new AtomicBoolean(false);
    let cleanupInThreadHappened = new AtomicBoolean(false);
    mainFinReg = new FinalizationRegistry<undefined>(() => {
        cleanupInMainHappened.store(true);
    });
    await doInWorker(() => {
        workerFinReg = new FinalizationRegistry<undefined>(() => {
            cleanupInWorkerHappened.store(true);
        });
    });
    let cleanupFinishedResolve: (() => void) | undefined;
    let cleanupFinished = new Promise<void>((resolve) => {
        cleanupFinishedResolve = () => { resolve(undefined); };
    });
    await first.run((): void => {
        threadRegistry = new FinalizationRegistry<undefined>(() => {
            cleanupInThreadHappened.store(true);
            cleanupFinishedResolve!();
        });
    });
    register(mainFinReg!);
    register(workerFinReg!);
    register(threadRegistry!);
    await first.run((): void => {
        startGCWithCleanup(GC.Cause.YOUNG);
    });
    await cleanupFinished;
    arktest.assertEQ(cleanupInMainHappened.load(), false);
    arktest.assertEQ(cleanupInWorkerHappened.load(), false);
    arktest.assertEQ(cleanupInThreadHappened.load(), true);
}

/**
 * A collection on one dedicated thread must leave the other thread's registry alone.
 */
async function cleanupInSameThreadTest(): Promise<void> {
    let cleanup1Happened = new AtomicBoolean(false);
    let cleanup2Happened = new AtomicBoolean(false);
    let cleanupFinishedResolve: (() => void) | undefined;
    let cleanupFinished = new Promise<void>((resolve) => {
        cleanupFinishedResolve = () => { resolve(undefined); };
    });
    await first.run((): void => {
        threadRegistry = new FinalizationRegistry<undefined>(() => {
            cleanup1Happened.store(true);
            cleanupFinishedResolve!();
        });
    });
    await second.run((): void => {
        threadRegistry2 = new FinalizationRegistry<undefined>(() => {
            cleanup2Happened.store(true);
        });
    });
    register(threadRegistry!);
    register(threadRegistry2!);
    await first.run((): void => {
        startGCWithCleanup(GC.Cause.YOUNG);
    });
    await second.run((): void => {
        Coroutine.Schedule();
    });
    await cleanupFinished;
    arktest.assertEQ(cleanup1Happened.load(), true);
    arktest.assertEQ(cleanup2Happened.load(), false);
}

async function surviveGCTest(): Promise<void> {
    let cleanupFinishedResolve: (() => void) | undefined;
    let cleanupFinished = new Promise<void>((resolve) => {
        cleanupFinishedResolve = () => { resolve(undefined); };
    });
    await first.run((): void => {
        threadRegistry = new FinalizationRegistry<undefined>(() => {
            cleanupFinishedResolve!();
        });
    });
    register(threadRegistry!);
    // This GC must enqueue FinRegNode and don't clean up it.
    startGCWithCleanup(GC.Cause.YOUNG);
    // This GC must not collect FinRegNode.
    startGCWithCleanup(GC.Cause.FULL);
    // This GC should cleanup FinRegNode
    await first.run((): void => {
        startGCWithCleanup(GC.Cause.FULL);
    });
    await cleanupFinished;
}

function main() {
    first.start();
    second.start();
    try {
        let testsuite = new FinRegTestSuite();
        testsuite.addAsyncTest('cleanupInMainTest', cleanupInMainTest);
        testsuite.addAsyncTest('cleanupInWorkerTest', cleanupInWorkerTest);
        testsuite.addAsyncTest('cleanupInThreadTest', cleanupInThreadTest);
        testsuite.addAsyncTest('cleanupInSameThreadTest', cleanupInSameThreadTest);
        testsuite.addAsyncTest('surviveGCTest', surviveGCTest);
        return testsuite.run();
    } finally {
        first.close();
        second.close();
    }
}
