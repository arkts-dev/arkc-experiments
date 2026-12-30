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

module arkruntime part

// The owner serializes queue access with its state changes. A waiter is
// visible before the owner releases the lock, so a signal cannot be lost.
final class Waiter {
    readonly ready = new PromiseWithResolvers<void>();
    next: Waiter | undefined;
}

export final class AsyncWaitQueue {
    private head: Waiter | undefined;
    private tail: Waiter | undefined;

    wait(): Promise<void> {
        const waiter = new Waiter();
        const tail = this.tail;
        if (tail === undefined) {
            this.head = waiter;
        } else {
            tail.next = waiter;
        }
        this.tail = waiter;
        return waiter.ready.promise;
    }

    take(): PromiseWithResolvers<void> | undefined {
        const waiter = this.head;
        if (waiter === undefined) {
            return undefined;
        }
        this.head = waiter.next;
        if (this.head === undefined) {
            this.tail = undefined;
        }
        return waiter.ready;
    }

    notifyOne(): void {
        this.take()?.resolve(undefined);
    }
}
