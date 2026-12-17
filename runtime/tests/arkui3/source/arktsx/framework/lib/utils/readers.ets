/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { memo, memo_skip } from 'arkui.incremental.runtime.annotations'
import {
    getCurrentStateManager,
    rememberDisposable,
    rememberMutableState,
} from "arkui.incremental.runtime"
import { Reader, PushReader, PushSink } from "arktsx.io"

// Reader.read() is awaited before delivery. If T is itself a Promise, the
// callback receives its resolved payload, not that Promise object. Keep this
// distinct from the synchronous item contract of PushReader below.
@memo
export function rememberReaderLaunch<T>(
    @memo_skip sourceGetter: () => Reader<T>,
    @memo_skip onNext: (element: Awaited<T> | undefined) => void): void {
    rememberReadLoop<T>(sourceGetter, onNext, false)
}

@memo
export function rememberReader<T>(
    @memo_skip sourceGetter: () => Reader<T>,
    @memo_skip onNext: (element: Awaited<T> | undefined) => void): void {
    rememberReadLoop<T>(sourceGetter, onNext, true)
}

@memo
function rememberReadLoop<T>(
    @memo_skip sourceGetter: () => Reader<T>,
    @memo_skip onNext: (element: Awaited<T> | undefined) => void,
    closeOnExit: boolean): void {
    rememberDisposable<AtomicBoolean>(() => {
        const source = sourceGetter()
        const manager = getCurrentStateManager()
        const stopped = new AtomicBoolean(false)
        const deliver = (item: Awaited<T> | undefined): void => {
            manager.scheduleCallback(() => {
                if (!stopped.load()) onNext(item)
            })
        }
        launch(async () => {
            try {
                while (!stopped.load()) {
                    const value = await source.read()
                    deliver(value)
                    if (value === undefined) break
                }
            } catch (e) {
                console.error(`[rememberReader] error: ${e}`)
                deliver(undefined)
            } finally {
                if (closeOnExit) source.close()
            }
        })
        return stopped
    }, (stopped?: AtomicBoolean): void => { stopped?.store(true) })
}

class CallbackPushSink<T> implements PushSink<T> {
    private handleNext: (item: T) => void
    private handleDone: () => void
    private handleError: (e: Throwable) => void

    constructor(
        onNext: (item: T) => void,
        onDone: () => void,
        onError: (e: Throwable) => void
    ) {
        this.handleNext = onNext
        this.handleDone = onDone
        this.handleError = onError
    }

    onNext(item: T): void {
        this.handleNext(item)
    }

    onDone(): void {
        this.handleDone()
    }

    onError(e: Throwable): void {
        this.handleError(e)
    }
}

@memo
export function rememberPushReader<T>(
    @memo_skip sourceGetter: () => PushReader<T>,
    @memo_skip onNext: (element: T | undefined) => void): void {
    let stop = rememberMutableState(false)
    rememberDisposable<Promise<void>>(
        async (): Promise<void> => {
            const source = sourceGetter()
            try {
                const sink = new CallbackPushSink<T>(
                    (item: T) => {
                        if (!stop.value) {
                            onNext(item)
                        }
                    },
                    () => {
                        if (!stop.value) {
                            onNext(undefined)
                        }
                    },
                    (e) => {
                        console.error(`[rememberPushReader] error: ${e}`)
                        if (!stop.value) {
                            onNext(undefined)
                        }
                    }
                )
                source.start(sink)
            } catch (e) {
                console.error(`[rememberPushReader] error: ${e}`)
                onNext(undefined)
            }
        },
        (result?: Promise<void>): void => {
            stop.value = true
        }
    )
}
