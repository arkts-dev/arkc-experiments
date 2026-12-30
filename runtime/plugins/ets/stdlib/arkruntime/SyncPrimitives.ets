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

module arkruntime part

// These final classes are mirrored by the VM. Native operations are bound to
// the concrete receiver instead of accepting arbitrary Object handles.
@annotation.InternalAPI
export final class SyncWaitersList {
    public constructor() {
        this.head = 0;
        this.tail = 0;
    }

    private head: long;
    private tail: long;
}

/// One-shot event; waiting after it has fired does not block.
@annotation.InternalAPI
export final class SyncEvent {
    public constructor() {
        this.waitersList = new SyncWaitersList();
        this.state = 0;
    }

    public native wait(): void;
    public native fire(): void;

    private waitersList: SyncWaitersList;
    private state: int;
}

/// Condition variable. The caller must hold the mutex for all operations.
@annotation.InternalAPI
export final class SyncCondVar {
    public constructor() {
        this.waitersList = new SyncWaitersList();
        this.waiters = 0;
    }

    /// Releases the mutex before waiting and reacquires it before returning.
    public native wait(mutex: Mutex): void;
    public native notifyOne(mutex: Mutex): void;
    public native notifyAll(mutex: Mutex): void;

    private waitersList: SyncWaitersList;
    private waiters: int;
}

/// Provides exclusive access to a critical section without coroutine switching.
@annotation.InternalAPI
export final class SyncQueueSpinlock {
    public constructor() {
        this.tail = 0;
    }

    public native guard(callback: () => void): void;

    private tail: long;
}
