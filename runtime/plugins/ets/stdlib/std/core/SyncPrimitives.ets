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

import { SyncWaitersList } from "arkruntime";

export interface Lock {
    /**
     * The method acquires associated lock and gives access to the critical section.
     * Otherwise, blocks current coroutine until other coroutine will unlock the mutex.
     */
    lock(): void;

    /**
     * The method releases associated lock and unblocks blocked coroutines.
     * Should be called at the end of the critical section. 
     */
    unlock(): void;
}

/// Coroutine mutex. This allows to get exclusive access to the critical section.
export final class Mutex implements Lock {
    public constructor() {
        this.state = 0;
    }

    public lockGuard(callback: () => void): void {
        this.lock();
        try {
            callback();
        } finally {
            this.unlock();
        }
    }

    /**
     * Method gives exclusive access to critical section is case of successful mutex lock.
     * Otherwise, blocks current coroutine until other coroutine will unlock the mutex.
     */
    public lock(): void {
        this.lockImpl();
    }

    /**
     * Calling the method means exiting the critical section.
     * If there are blocked coroutines, unlocks one of them.
     */
    public unlock(): void {
        this.unlockImpl();
    }

    private native lockImpl(): void;
    private native unlockImpl(): void;

    private state: long;
}

export final class RWLock {
    public constructor() {
        this.rLock = new ReadLock(this);
        this.wLock = new WriteLock(this);
        this.readers = new SyncWaitersList();
        this.writers = new SyncWaitersList();
        this.state = 0;
    }

    public readLock(): ReadLock {
        return this.rLock;
    }

    public writeLock(): WriteLock {
        return this.wLock;
    }

    private rLock: ReadLock;
    private wLock: WriteLock;
    private readers: SyncWaitersList;
    private writers: SyncWaitersList;
    private state: long;
}

export final class ReadLock implements Lock {
    public constructor(lock: RWLock) {
        this.rwLock = lock;
    }

    /// Acquires lock and allows to get shared with other readers access to the critical seciton
    public lock(): void {
        ReadLock.lock(this.rwLock);
    }

    /**
     * Releases lock and unblocks waiters
     * NOTE: readers have higher priority for unblocking than writers
     */
    public unlock(): void {
        ReadLock.unlock(this.rwLock);
    }

    private static native lock(rwLock: RWLock): void;
    private static native unlock(rwLock: RWLock): void;

    private rwLock : RWLock;
}

export final class WriteLock implements Lock {
    public constructor(lock: RWLock) {
        this.rwLock = lock;
    }

    /// Acquires lock and allows to get exclusive access to the critical seciton
    public lock(): void {
        WriteLock.lock(this.rwLock);
    }

    /**
     * Releases lock and unblocks waiters
     * NOTE: readers have higher priority for unblocking than writers
     */
    public unlock(): void {
        WriteLock.unlock(this.rwLock);
    }

    private static native lock(rwLock: RWLock): void;
    private static native unlock(rwLock: RWLock): void;

    private rwLock : RWLock;
}
