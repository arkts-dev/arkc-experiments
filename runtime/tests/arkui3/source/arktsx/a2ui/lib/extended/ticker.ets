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

import { memo } from 'arkui.incremental.runtime.annotations'
import { scheduleCallback, remember } from 'arkui.incremental.runtime'
import { ComponentCommonOptions, DynamicValueResolver } from "../types"
import { parseEventHandlers, EventHandlerChain } from "./common"
import { currentSurfaceState, currentDynamicValueResolver, SurfaceState } from "../state"

function fireTick(onTick: EventHandlerChain, resolver: DynamicValueResolver, surfaceState: SurfaceState): void {
    scheduleCallback(() => {
        // The surface may have been deleted between scheduling and firing
        // (e.g. the user switched case files in the browser). Guarded writes
        // on a stale SurfaceState are harmless no-ops, but a throw here would
        // surface as an unhandled error every interval — so swallow quietly.
        try {
            onTick.wire(resolver, surfaceState)()
        } catch (_e) {
        }
    })
}

export class ExtendedTickerOptions extends ComponentCommonOptions {
    intervalMs?: number
    repeat?: boolean
    onTick?: EventHandlerChain
    constructor() { super() }

    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedTickerOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedTickerOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const intervalElem = jsonElement.tryGetElement("intervalMs")
        if (intervalElem !== undefined && intervalElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.intervalMs = intervalElem.asDouble().toInt()
        }
        const repeatElem = jsonElement.tryGetElement("repeat")
        if (repeatElem !== undefined) {
            const kind = repeatElem.jsonType
            if (kind === jsonx.JsonType.JsonTrue || kind === jsonx.JsonType.JsonFalse) {
                options.repeat = repeatElem.asBoolean()
            }
        }
        options.onTick = parseEventHandlers(jsonElement, "onTick")
        return options
    }
}

/** Plain (non-reactive) holder — mutating it during render is allowed. */
class TickerGuard {
    started: boolean = false
    timerId: int = 0
}

@memo
export function ExtendedTicker(options: ExtendedTickerOptions): void {
    const scheduler = SurfaceState.scheduler
    if (scheduler === undefined) return
    const onTick = options.onTick
    if (onTick === undefined) return

    const intervalMs: int = options.intervalMs !== undefined ? options.intervalMs!.toInt() : 1000
    const surfaceState = currentSurfaceState()
    const resolver = currentDynamicValueResolver()

    const guard = remember<TickerGuard>((): TickerGuard => new TickerGuard())
    if (!guard.started) {
        guard.started = true
        const doRepeat: boolean = options.repeat !== undefined ? options.repeat! : true
        guard.timerId = scheduler.setInterval((): void => {
            if (surfaceState.isDisposed) {
                // Surface was deleted (e.g. case switched in the browser):
                // stop the interval — nothing will ever read this state again.
                scheduler.clearInterval(guard.timerId)
                return
            }
            fireTick(onTick, resolver, surfaceState)
            if (!doRepeat) {
                scheduler.clearInterval(guard.timerId)
            }
        }, intervalMs)
    }
}
