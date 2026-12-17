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

package std.concurrency;

import { AsyncWaitQueue } from "arkruntime";

/** Non-reentrant mutex. Contended acquisitions suspend in FIFO order. */
export final class AsyncMutex {
    private readonly guard = new Mutex();
    private readonly waiters = new AsyncWaitQueue();
    private locked: boolean = false;

    lock(): Promise<void> {
        this.guard.lock();
        try {
            if (this.locked) {
                return this.waiters.wait();
            }
            this.locked = true;
        } finally {
            this.guard.unlock();
        }
        return Promise.resolve();
    }

    unlock(): void {
        let next: PromiseWithResolvers<void> | undefined;
        this.guard.lock();
        try {
            if (!this.locked) {
                throw new IllegalLockStateError();
            }
            next = this.waiters.take();
            // Transfer ownership directly. A new caller must queue behind the
            // selected waiter even if its continuation has not resumed yet.
            this.locked = next !== undefined;
        } finally {
            this.guard.unlock();
        }
        next?.resolve(undefined);
    }

    async withLock<T>(action: () => T): Promise<Awaited<T>> {
        await this.lock();
        try {
            return await action();
        } finally {
            this.unlock();
        }
    }
}
