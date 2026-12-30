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

module std.core part

/**
 * Runs one action on a dedicated thread. To run a suspending action, enter it
 * with waitForCompletion so the thread services its callbacks until it settles.
 */
export final class Thread {
    private readonly guard = new Mutex();
    private readonly name: string;
    private action: (() => void) | undefined;
    private completion: Promise<void> | undefined;

    constructor(action: () => void, name: string = "Thread") {
        this.action = action;
        this.name = name;
    }

    /** Start once. If the VM cannot create a thread, the action remains available. */
    start(): void {
        this.guard.lock();
        try {
            const action = this.action;
            if (action === undefined) {
                throw new IllegalStateError("Thread already started");
            }
            this.completion = Thread.startNative(action, this.name);
            this.action = undefined;
        } finally {
            this.guard.unlock();
        }
    }

    /** Repeated joins observe the same completion or failure without blocking the caller. */
    join(): Promise<void> {
        this.guard.lock();
        try {
            const result = this.completion;
            if (result === undefined) {
                throw new IllegalStateError("Thread has not started");
            }
            if (Thread.isCurrent(result)) {
                throw new IllegalStateError("A thread cannot join itself");
            }
            return result;
        } finally {
            this.guard.unlock();
        }
    }

    private static native isCurrent(completion: Promise<void>): boolean;
    private static native startNative(action: () => void, name: string): Promise<void>;
}
