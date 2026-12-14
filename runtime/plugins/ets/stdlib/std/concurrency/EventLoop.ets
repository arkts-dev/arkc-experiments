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
package std.concurrency;

import { Coroutine, SyncEvent, SyncQueueSpinlock } from "arkruntime";
import { CoroutineExtras } from "arkruntime/debug";

type TimerId = int;
type Callback = () => void;

// NOTE(panferovi): fix signature after #25420
/**
 * @internal
 */
native function launchSameWorker(callback: Object): void;

class EventLoop {
    constructor(workerId: WorkerId) {
        this.workerId = workerId;
        this.initEvent = new SyncEvent();
        this.timerQueue = new Array<Timer>();
    }

    static createTimer(callback: Callback, delay: int, repeat: boolean): Timer {
        return EventLoop.timerTable.createTimer(callback, delay, repeat);
    }

    static clearTimer(id: TimerId) {
        return EventLoop.timerTable.clearTimer(id);
    }

    static getOrCreate(): EventLoop {
        return EventLoop.registry.getOrCreateEventLoop();
    }

    public init() {
        launchSameWorker(() => { this.pollLoop(); } as Object);
    }

    public registerTimer(timer: Timer) {
        this.timerQueue.push(timer);
        this.initEvent.fire();
    }

    private pollLoop() {
        this.initEvent.wait();
        this.pollTimers();
        EventLoop.registry.removeEventLoop(this.workerId);
    }

    private pollTimers() {
        while (this.timerQueue.length != 0) {
            this.updateTimers();
            this.invokeTimers();
            Coroutine.Schedule();
        }
    }

    private updateTimers() {
        this.timerQueue = EventLoop.timerTable.removeClearedTimers(this.timerQueue);
        let currentTime = Date.now();
        this.timerQueue.forEach((timer: Timer) => { timer.updateDelay(currentTime.toDouble()); });
    }

    private invokeTimers() {
        this.timerQueue.forEach((timer: Timer) => {
            if (!timer.isExpired()) {
                return;
            }
            timer.invoke();
            if (timer.needRepeat()) {
                timer.reset();
            } else {
                EventLoop.timerTable.clearTimer(timer.getId());
            }
        });
    }

    private workerId: WorkerId;
    private initEvent: SyncEvent;
    private timerQueue: Array<Timer>;
    private static registry = new Registry();
    private static timerTable = new TimerTable();
};

class Registry {
    constructor() {
        this.eventLoops = new Map<WorkerId, EventLoop>();
        this.registryLock = new SyncQueueSpinlock();
    }

    public getOrCreateEventLoop(): EventLoop {
        let workerId = CoroutineExtras.getWorkerId();
        let eLoop: EventLoop | undefined;
        let needInit = false;
        this.registryLock.guard(() => {
            eLoop = this.eventLoops.get(workerId);
            needInit = eLoop === undefined;
            if (needInit) {
                eLoop = new EventLoop(workerId);
                this.eventLoops.set(workerId, eLoop!);
            }
        });
        if (needInit) {
            eLoop!.init();
        }
        return eLoop!;
    }

    public removeEventLoop(workerId: WorkerId) {
        this.registryLock.guard(() => {
            this.eventLoops.delete(workerId);
        });
    }

    private eventLoops: Map<WorkerId, EventLoop>;
    private registryLock: SyncQueueSpinlock;
};

class Timer {
    constructor(callback: Callback, delay: int, repeat: boolean, id: TimerId) {
        this.callback = callback;
        this.delay = delay;
        this.repeat = repeat;
        this.id = id;
        this.startTime = Date.now().toDouble();
        this.elapsedTime = 0;
    }

    public updateDelay(time: number) {
        this.elapsedTime += time - this.startTime;
        this.startTime = time;
    }

    public isExpired(): boolean {
        return this.delay <= this.elapsedTime;
    }

    public invoke() {
        launchSameWorker(this.callback as Object);
    }

    public getId(): TimerId {
        return this.id;
    }

    public needRepeat(): boolean {
        return this.repeat;
    }

    public reset() {
        this.startTime = Date.now().toDouble();
        this.elapsedTime = 0;
    }

    private callback: Callback;
    private delay: int;
    private repeat: boolean;
    private id: TimerId;
    private startTime: number;
    private elapsedTime: number;
};

class TimerTable {
    constructor() {
        // IDs must be positive integers beginning at 1.
        this.nextFreeId = 1;
        this.tableSpinlock = new SyncQueueSpinlock();
        this.timers = new Map<TimerId, Timer>();
    }

    public createTimer(callback: Callback, delay: int, repeat: boolean): Timer {
        let timer: Timer | undefined;
        this.tableSpinlock.guard(() => {
            let timerId = this.nextFreeId++;
            timer = new Timer(callback, delay, repeat, timerId);
            this.timers.set(timerId, timer!);
        });
        return timer!;
    }

    public findTimer(id: TimerId): Timer | undefined {
        let timer: Timer | undefined;
        this.tableSpinlock.guard(() => {
            timer = this.timers.get(id);
        });
        return timer;
    }

    public clearTimer(id: TimerId) {
        this.tableSpinlock.guard(() => {
            this.timers.delete(id);
        });
    }

    public removeClearedTimers(timerQueue: Array<Timer>): Array<Timer> {
        let updatedTimers: Array<Timer> | undefined = undefined;
        let startIdx = 0;
        this.tableSpinlock.guard(() => {
            for (let idx = 0; idx < timerQueue.length; ++idx) {
                if (!this.timers.has(timerQueue[idx].getId())) {
                    if (updatedTimers === undefined) {
                        updatedTimers = new Array<Timer>();
                    }
                    // copy from start idx to removed timer
                    for (let subIdx = startIdx; subIdx < idx; ++subIdx) {
                        updatedTimers!.push(timerQueue[subIdx]);
                    }
                    startIdx = idx + 1;
                }
            }
        });
        if (updatedTimers !== undefined) {
            // copy from start idx to the end
            for (let subIdx = startIdx; subIdx < timerQueue.length; ++subIdx) {
                updatedTimers!.push(timerQueue[subIdx]);
            }
        }
        return updatedTimers !== undefined ? updatedTimers! : timerQueue;
    }

    private nextFreeId: TimerId;
    private tableSpinlock: SyncQueueSpinlock;
    private timers: Map<TimerId, Timer>;
};
