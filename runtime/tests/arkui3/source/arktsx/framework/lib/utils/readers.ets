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
    remember,
    rememberDisposable,
    rememberMutableState,
    scheduleCallback,
    setCurrentStateManager,
} from "arkui.incremental.runtime"
import { Reader, PushReader, PushSink } from "arktsx.io"

// Reader.read() is awaited before delivery. If T is itself a Promise, the
// callback receives its resolved payload, not that Promise object. Keep this
// distinct from the synchronous item contract of PushReader below.
@memo
export function rememberReaderLaunch<T>(
    @memo_skip sourceGetter: () => Reader<T>,
    @memo_skip onNext: (element: Awaited<T> | undefined) => void): void {
    let stop = rememberMutableState(false)
    rememberDisposable<Promise<void>>(
        () => new Promise<void>((resolve) => {
            const source = sourceGetter()
            // TODO: launch in ambient dispatcher, when available.
            launch(async () => {
                try {
                    while (!stop.value) {
                        let value = await source.read()
                        scheduleCallback(() => onNext(value))
                        if (value == undefined) break
                    }
                } catch (e) {
                    scheduleCallback(() => onNext(undefined))
                } finally {
                    resolve(undefined)
                }
            })
        }),
        (job?: Promise<void>): void => {
            stop.value = true
            //TODO: job?.Await()
        }
    )
}

/** Cooperative stop flag for the reader loop. Plain field, NOT MutableState:
 *  the loop runs on a launch() worker where no StateManager exists, so state
 *  reads would throw; dispose flips this from the main context. */
class ReaderStopFlag {
    stopped: boolean = false
}

@memo
export function rememberReader<T>(
    @memo_skip sourceGetter: () => Reader<T>,
    @memo_skip onNext: (element: Awaited<T> | undefined) => void): void {
    const stop = remember((): ReaderStopFlag => new ReaderStopFlag())
    rememberDisposable<Promise<void>>(
        () => new Promise<void>((resolve) => {
            const source = sourceGetter()
            // Same scheduling discipline as rememberReaderLaunch above: the
            // read loop runs via launch() on a dispatcher worker (a bare
            // async loop on the main context starves in the headless test
            // loop, which never yields the JS thread to microtasks), and
            // every delivery hops back through scheduleCallback — state
            // writes in onNext must land on the main context, in order.
            // The worker must be seeded with the app's StateManager first
            // (same pattern GazeController uses for its inference worker):
            // scheduleCallback from an unseeded worker throws.
            const manager = getCurrentStateManager()
            launch(async () => {
                setCurrentStateManager(manager)
                try {
                    while (!stop.stopped) {
                        const value = await source.read()
                        scheduleCallback(() => onNext(value))
                        if (value == undefined) break
                    }
                    source.close()
                } catch (e) {
                    console.error(`[rememberReader] error: ${e}`)
                    scheduleCallback(() => onNext(undefined))
                } finally {
                    resolve(undefined)
                }
            })
        }),
        (result?: Promise<void>): void => {
            stop.stopped = true
        }
    )
}

class CallbackPushSink<T> implements PushSink<T> {
    private handleNext: (item: T) => void
    private handleDone: () => void
    private handleError: (e: Error) => void

    constructor(
        onNext: (item: T) => void,
        onDone: () => void,
        onError: (e: Error) => void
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

    onError(e: Error): void {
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
                    (e: Error) => {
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
