/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

export function errorAsString(error: Any): string {
    if (error instanceof Throwable) {
        const stack = error.stack;
        // @SuppressWarnings("implicit-truthiness")
        return stack ? error.toString() + '\n' + stack : error.toString();
    }
    return JSON.stringify(error);
}

export function unsafeCast<T>(value: Object): T {
    // @SuppressWarnings("unchecked-cast")
    return value as T;
}

export function scheduleCoroutine(): void {
    Coroutine.Schedule();
}

export function memoryStats(): string {
    return `used ${GC.getUsedHeapSize()} free ${GC.getFreeHeapSize()}`;
}

export function launchJob(task: () => void): Promise<Any> {
    return launch(task);
}
