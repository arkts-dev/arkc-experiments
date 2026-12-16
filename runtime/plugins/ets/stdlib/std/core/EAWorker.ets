/*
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

package std.core;

import { CoroutineExtras } from "arkruntime/debug";

type Task = () => void;
type ErrorHandlerType = (error: Error) => void;

/**
 * @enum defines the worker priority
 */
export enum WorkerPriority {
    PRIORITY_IDLE = 0,
    PRIORITY_LOW = 1,
    PRIORITY_DEFAULT = 2,
    PRIORITY_HIGH = 3,
    PRIORITY_DEADLINE_REQUEST = 4,
    PRIORITY_USER_INTERACTION = 5,
}

const INVALID_WORKER_ID = -1;
const MAIN_WORKER_ID = 0;

/**
 * This class is needed to run Task in exclusive mode:
 * elaunch method creates a new worker and this task will be scheduled on it.
 * All child coroutines will be scheduled on the same worker.
 */
class ExclusiveLauncher {
    /**
     * Run task in exclusive mode
     * Creates a new worker
     *
     * @param { Task } task will be scheduled on created worker
     * @param { string } name the name of the worker
     * @returns { int } the id of the worker
     */
    static native elaunch(task: Object, joiningPromise: Promise<void>, name: string): int;
};

/**
 * Helper class for ExclusiveLauncher that allows to use
 * the same exclusive worker for several tasks
 */
export class EAWorker {
    private worker: InternalWorker;
    private priority: WorkerPriority = WorkerPriority.PRIORITY_HIGH;
    private loopStarted = new AtomicFlag(false);
    private loopJoined = new AtomicFlag(false);
    private initialTask: Task = () => {};
    private static workers = new containers.ConcurrentHashMap<int, EAWorker>();
    private static activeUserWorkers = new AtomicInt(0);
    private static readonly mainWorker = new EAWorker(new MainWorker());
    private isTaskpool = false;
    private userWorkerSlotReserved = new AtomicInt(0);

    /**
     * Create EAWorker instance
     */
    constructor() {
        this("EAWorker");
    }

    /**
     * Create EAWorker instance with specified name
     * @param { string } name The name of the worker
     */
    constructor(name: string) {
        this.worker = new StaticWorker(name);
    }

    /**
     * Create EAWorker instance with specified task
     * @param { Task } task The task function to execute
     */
    constructor(task: Task) {
        this("EAWorker", task);
    }

    /**
     * Create EAWorker instance with specified name and task
     * @param { string } name The name of the worker
     * @param { Task } task The task function to execute
     */
    constructor(name: string, task: Task) {
        this.worker = new StaticWorker(name);
        this.initialTask = task;
    }

    private constructor(worker: MainWorker) {
        this.worker = worker;
        this.loopStarted.set(true);
        EAWorker.workers.set(this.worker.getWorkerId(), this);
    }

    /**
     * Create EAWorker instance with specified name and whether it is a taskpool worker
     * Internal usage only
     * @param { string } name The name of the worker
     * @param { Object } task The initial task to execute
     * @param { boolean } isTaskpool true if the worker is a taskpool worker
     */
    protected constructor(task: Object, name: string, isTaskpool: boolean = false) {
        this.isTaskpool = isTaskpool;
        // @SuppressWarnings("unchecked-cast")
        this.initialTask = task as Task;
        this.worker = new StaticWorker(name);
    }

    protected setInitialTask(task: Task): void {
        this.initialTask = task;
    }

    /**
     * Get all registered EAWorker instances.
     *
     * @returns { containers.ConcurrentHashMap<int, EAWorker> }
     *   A concurrent hash map containing all EAWorker instances,
     *   keyed by their integer identifiers.
     */
    private static getWorkers(): containers.ConcurrentHashMap<int, EAWorker> {
        return EAWorker.workers;
    }

    /**
     * Get the worker identifier
     * @returns { int } The unique identifier of the worker
     */
    public getWorkerId(): int | undefined {
        let wId = this.worker.getWorkerId();
        return wId != INVALID_WORKER_ID ? wId : undefined;
    }

    /**
     * Get the name of the worker
     * @returns { string } The name of the worker
     */
    public getName(): string {
        return this.worker.getName();
    }

    /**
     * Start the worker execution
     * Begins processing tasks in the worker thread
     */
    public start(): void {
        if ((this.loopStarted.get() || this.loopJoined.get()) && !this.isMain()) {
            throw new Error('EAWorker:: Worker already started or quit');
        }
        this.reserveUserWorkerSlot();
        try {
            this.worker.start(() => {
                try {
                    EAWorker.getWorkers().set(CoroutineExtras.getWorkerId(), this);
                    this.initialTask();
                } catch (e) {
                    const handler = this.worker.getErrorHandler();
                    if (handler === undefined) {
                        this.releaseUserWorkerSlot();
                        throw e;
                    }
                    handler(e);
                }
            });
        } catch (e) {
            this.releaseUserWorkerSlot();
            throw e;
        }
        if (this.worker.getWorkerId() != INVALID_WORKER_ID) {
            EAWorker.getWorkers().set(this.worker.getWorkerId(), this);
        }
        this.worker.setPriority(this.priority);
        this.loopStarted.set(true);
    }

    /**
     * Check if the worker is currently alive and running
     * @returns { boolean } True if the worker is alive, false otherwise
     */
    public isAlive(): boolean {
        return this.loopStarted.get() && !this.loopJoined.get();
    }

    /**
     * Set the priority of the worker
     * @param { WorkerPriority } priority The new priority value for the worker
     */
    public setPriority(priority: WorkerPriority): void {
        if (this.loopStarted.get()) {
            this.worker.setPriority(priority);
        }
        this.priority = priority;
    }

    /**
     * Get the current priority of the worker
     * @returns { WorkerPriority } The current priority value of the worker
     */
    public getPriority(): WorkerPriority {
        return this.priority;
    }

    /**
     * Quit the worker
     * Waits for pending tasks to complete before stopping the worker
     */
    public quit(): void {
        let p = this.join();
        // @SuppressWarnings("await-sync")
        p.awaitSync();
    }

    /**
     * Set the uncaught exception handler for the worker
     * @param { (error: Error) => void } handler The exception handler function
     */
    public setUncaughtExceptionHandler(handler: (error: Error) => void): void {
        this.worker.setErrorHandler(handler);
    }

    /**
     * Get the current uncaught exception handler
     * @returns { (error: Error) => void } The current exception handler function
     */
    public getUncaughtExceptionHandler(): ErrorHandlerType | undefined {
        return this.worker.getErrorHandler();
    }

    /**
     * Get the main worker instance
     * @returns { EAWorker } The main worker instance
     */
    public static main(): EAWorker {
        return EAWorker.mainWorker;
    }

    /**
     * Get the current worker instance
     * @returns { EAWorker } The current worker instance
     */
    public static current(): EAWorker | undefined {
        let currentWorker = EAWorker.getWorkers().get(CoroutineExtras.getWorkerId());
        if (currentWorker !== undefined && currentWorker.isTaskpool) {
            throw new Error('EAWorker:: Cannot get current worker in taskpool');
        }
        return currentWorker;
    }

    /**
     * Run task in EAWorker
     * Note: it has no effect if EAWorker was stoped
     *
     * @param { Function } task function to execute
     * @param { ...Any } args argumnents for task to execute with
     * @returns { Promise<R> } Promise that represents the task
     */
    public run<R> (task: Function, ...args: FixedArray<Any>): Promise<R> {
        if (!this.loopStarted.get()) {
            throw new Error('EAWorker:: Cannot run task when worker is not started');
        }
        return this.worker.run<R>(task, ...args);
    }

    public static postToMain<R>(coroFun: Function, launchParams: LaunchParams, ...args: FixedArray<Any>) : Promise<R> {
        return EAWorker.postTaskToMain<R>(coroFun, args, launchParams.abortFlag);
    }

    public static postToMain<R>(coroFun: Function, ...args: FixedArray<Any>) : Promise<R> {
        return EAWorker.postTaskToMain<R>(coroFun, args, false);
    }
    /**
     * Post task to main worker
     * Note: it has no effect if EAWorker was stoped
     */
    private static postTaskToMain<R>(coroFun: Function, args: FixedArray<Any>, abort: boolean) : Promise<R> {
        let wrappedTask = (): R => {
            // @SuppressWarnings("unchecked-cast")
            return coroFun.unsafeCall(...args) as R;
        }
        let lParams: LaunchParams = {
            workerGroupId: WorkerGroup.generateGroupId(WorkerDomain.EXACT_ID, [MAIN_WORKER_ID]),
            abortFlag: abort
        };
        return launch(lParams, wrappedTask)
    }

    /**
     * Stop EAWorker
     * This method closes run queue and detaches worker
     * Note: it's required to call join for EAWorker
     * @returns { Promise<void> } Promise that resolves when the worker has joined
     */
    public join(): Promise<void> {
        if (!this.loopStarted.get()) {
             throw new Error('EAWorker:: Cannot stop worker before start');
        }
        let finalTask = () => {
            EAWorker.getWorkers().delete(this.worker.getWorkerId());
            this.releaseUserWorkerSlot();
        };
        let joinPromise = this.worker.join(finalTask);
        this.loopStarted.set(false);
        this.loopJoined.set(true);
        return joinPromise;
    }

    /**
     * Post task to EAWorker
     * @param { Task } task The task to post
     */
    public postTask(task: Task):void {
        if (this.isMain()) {
            EAWorker.postToMain<void>(task);
            return;
        }
        if (!this.loopStarted.get()) {
            throw new Error('EAWorker:: Cannot post task when worker is not started');
        }
        this.worker.run<void>(task);
    }

    private isMain() {
        return this === EAWorker.main();
    }

    private reserveUserWorkerSlot(): void {
        if (this.isTaskpool || this.isMain()) {
            return;
        }
        if (this.userWorkerSlotReserved.compareAndSwap(0, 1) != 0) {
            throw new Error('EAWorker:: Worker already started or quit');
        }
        const limit = CoroutineExtras.getExclusiveWorkersLimit();
        let reserved = false;
        while (!reserved) {
            const current = EAWorker.activeUserWorkers.load();
            if (current >= limit) {
                this.userWorkerSlotReserved.store(0);
                throw new CoroutinesLimitExceedError("The limit of Exclusive Workers has been reached");
            }
            if (EAWorker.activeUserWorkers.compareAndSwap(current, current + 1) == current) {
                reserved = true;
            }
        }
    }

    private releaseUserWorkerSlot(): void {
        if (this.userWorkerSlotReserved.exchange(0) == 1) {
            EAWorker.activeUserWorkers.fetchSub(1);
        }
    }
};

abstract class InternalWorker {
    private readonly name: string;
    protected workerId: int;
    private errorHandler: ErrorHandlerType | undefined = undefined;
    private readonly joiningPromise = new Promise<void>((res) => {});
    private readonly closing = new PromiseWithResolvers<void>();

    constructor(name: string, workerId: int) {
        this.name = name;
        this.workerId = workerId;
    }

    run<R>(task: Function, ...args: FixedArray<Any>): Promise<R> {
        // @SuppressWarnings("unchecked-cast")
        return this.runImpl<R>((): R => { return task.unsafeCall(...args) as R; });
    }

    abstract start(initialTask: Task): void;

    protected startImpl(initialTask: Task): void {
        let wrappedTask = () => {
            this.workerId = CoroutineExtras.getWorkerId();
            initialTask();
            // The worker stays available for local jobs until its final task completes.
            this.closing.promise.awaitResolution();
        }
        this.workerId = ExclusiveLauncher.elaunch(wrappedTask, this.joiningPromise, this.getName());
    }

    join(finalTask: Task): Promise<void> {
        this.runImpl<void>(() => {
            try {
                finalTask();
            } finally {
                this.closing.resolve(undefined);
            }
        });
        return this.joiningPromise;
    }

    getName(): string {
        return this.name;
    }

    getWorkerId(): int {
        return this.workerId;
    }

    setPriority(priority: WorkerPriority): void {
        this.runImpl<void>(() => { InternalWorker.setCurrentWorkerPriority(priority); });
    }

    setErrorHandler(handler: ErrorHandlerType): void {
        this.errorHandler = handler;
    }

    getErrorHandler(): ErrorHandlerType | undefined {
        return this.errorHandler;
    }

    public wrapTask<R>(task: () => R): () => R {
        let wrappedTask = (): R => {
            try {
                return task();
            } catch (e) {
                if (this.getErrorHandler() != undefined) {
                    this.getErrorHandler()!(e);
                }
                throw e;
            }
        };
        return wrappedTask;
    }

    protected runImpl<R>(task: () => R): Promise<R> {
        let wGroup: LaunchParams = {workerGroupId: WorkerGroup.generateGroupId(WorkerDomain.EXACT_ID, [this.workerId])};
        return launch(wGroup, this.wrapTask<R>(task))
    }

    /**
     * Set the priority of the worker
     * @param { int } priority The priority value for the worker
     */
    private static native setCurrentWorkerPriority(priority: int): void;

}

class StaticWorker extends InternalWorker {
    constructor(name: string) {
        super(name, INVALID_WORKER_ID);
    }

    start(initialTask: Task) {
        super.startImpl(initialTask);
    }
}

class MainWorker extends InternalWorker {
    constructor() {
        super("main", MAIN_WORKER_ID);
    }

    start(initialTask: Task): void {
        throw new Error('EAWorker:: Main worker cannot be started');
    }

    join(finalTask: Task): Promise<void> {
        throw new Error('EAWorker:: Main worker cannot be stopped');
    }

    override setPriority(priority: WorkerPriority): void {
        throw new Error('EAWorker:: Main worker cannot set priority');
    }

    override setErrorHandler(handler: ErrorHandlerType): void {
        throw new Error('EAWorker:: Main worker cannot have uncaught exception handler');
    }

    override getErrorHandler(): ErrorHandlerType | undefined {
        return undefined;
    }
}
