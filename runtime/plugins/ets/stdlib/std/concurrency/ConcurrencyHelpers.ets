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

module std.concurrency part

class NativeAsyncWorkHelper {
    static queue(executeCb: long, completeCb: long, data: long): void {
        NativeAsyncWorkHelper.queueInternal(executeCb, completeCb, data);
    }

    // Completion must resume on the worker that queued the native operation.
    private static async queueInternal(executeCb: long, completeCb: long, data: long): Promise<void> {
        await launch(() => NativeAsyncWorkHelper.asyncWorkNativeInvoke(executeCb, data, true));
        NativeAsyncWorkHelper.asyncWorkNativeInvoke(completeCb, data, true);
    }

    static sendEvent(workerId: int, executeCb: long, data: long, timeout: long): void {
        const submit = (): void => {
            launchInternalPromiseNative(() => NativeAsyncWorkHelper.eventNativeInvoke(executeCb, data, true), workerId);
        };
        if (timeout > 0) {
            setTimeout(submit, timeout.toInt());
        } else {
            submit();
        }
    }

    private static native asyncWorkNativeInvoke(nativeCb: long, data: long, needNativeScope: boolean): void;
    private static native eventNativeInvoke(nativeCb: long, data: long, needNativeScope: boolean): void;
}
