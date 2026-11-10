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
import {
    Easing,
    TimeAnimation,
    periodicAnimation,
    rememberAnimatedState,
    rememberDisposable,
    rememberMutableState,
    rememberNumberTransition,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import {
    Container,
    SizePolicy,
    Text,
    UseOpacity,
    ZStack,
} from "arktsx.ui"
import {
    ComponentCommonOptions,
    DynamicParser,
    DynamicString,
    SurfaceState,
    TickerScheduler,
    currentSurfaceState,
    renderChild,
} from "arktsx.a2ui"
import { currentSlideTheme, Marquee, SlideTheme } from "arktsx.preso"
import { resolveStringField } from "./dynamicValue"
import { DisplayTextRole, parseDisplayTextRole } from "./text"

// Signage primitives on framework components (no preso layout counterpart):
// Marquee (continuously scrolling strip), Clock (always-on time/date), and
// Rotator (child slides rotating on a dwell with a crossfade).

export enum MarqueeDirection {
    Left = 0,
    Right = 1,
}

export function parseMarqueeDirection(value: string): MarqueeDirection {
    switch (value) {
        case "left": return MarqueeDirection.Left
        case "right": return MarqueeDirection.Right
        // LLM-generated data must not kill the surface — unknown directions degrade to left.
        default: return MarqueeDirection.Left
    }
}

export class BillboardMarqueeOptions extends ComponentCommonOptions {
    content?: DynamicString
    /** Per-item rotation (preferred over one joined `content` string): each item shows in full. */
    items: string[] = []
    speed: double = 60.0
    direction: string = "left"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardMarqueeOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardMarqueeOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const contentElem = jsonElement.tryGetElement("content")
        if (contentElem === undefined) {
            const textElem = jsonElement.tryGetElement("text")
            if (textElem !== undefined) options.content = DynamicParser.parseDynamicString(textElem)
        } else {
            options.content = DynamicParser.parseDynamicString(contentElem)
        }
        const itemsElem = jsonElement.tryGetElement("items")
        if (itemsElem !== undefined && itemsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = itemsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                if (arr[i].jsonType === jsonx.JsonType.JsonString) options.items.push(arr[i].asString())
            }
        }
        const speedElem = jsonElement.tryGetElement("speed")
        if (speedElem !== undefined && speedElem.jsonType === jsonx.JsonType.JsonNumber) options.speed = speedElem.asDouble()
        const dirElem = jsonElement.tryGetElement("direction")
        if (dirElem !== undefined && dirElem.jsonType === jsonx.JsonType.JsonString) options.direction = dirElem.asString()
        return options
    }
}

@memo
export function BillboardMarquee(options: BillboardMarqueeOptions): void {
    // `items` rotates whole entries (one PR/story at a time); a legacy joined
    // `content` string becomes a single item the strip splits to fit.
    const items = options.items.length > 0
        ? options.items
        : [resolveStringField(options.content)]
    const theme = currentSlideTheme()
    // The strip spans the SlideCanvas (1920) minus the column's 40pt side padding.
    Marquee(items, 1840.0, theme.subtitleSize, theme.textSecondary, theme.fontFamily, 4000)
}

export enum ClockFormat {
    Time = 0,
    Date = 1,
    DateTime = 2,
}

export function parseClockFormat(value: string): ClockFormat {
    switch (value) {
        case "time": return ClockFormat.Time
        case "date": return ClockFormat.Date
        case "datetime": return ClockFormat.DateTime
        // LLM-generated data must not kill the surface — unknown formats degrade to datetime.
        default: return ClockFormat.DateTime
    }
}

function twoDigits(value: int): string {
    return value < 10 ? "0" + value.toString() : value.toString()
}

function formatClockDate(date: Date, format: ClockFormat): string {
    const hours = twoDigits(date.getHours())
    const minutes = twoDigits(date.getMinutes())
    if (format == ClockFormat.Date) {
        return date.getFullYear().toString() + "-" + twoDigits(date.getMonth() + 1) + "-" + twoDigits(date.getDate())
    }
    if (format == ClockFormat.DateTime) {
        return date.getFullYear().toString() + "-" + twoDigits(date.getMonth() + 1) + "-" + twoDigits(date.getDate()) +
            "  " + hours + ":" + minutes
    }
    return hours + ":" + minutes
}

export class BillboardClockOptions extends ComponentCommonOptions {
    format: string = "time"
    /** Type size for the timestamp: "caption" (default — a corner element), "body", "title" or "display". */
    role: string = "caption"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardClockOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardClockOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const formatElem = jsonElement.tryGetElement("format")
        if (formatElem !== undefined && formatElem.jsonType === jsonx.JsonType.JsonString) options.format = formatElem.asString()
        const roleElem = jsonElement.tryGetElement("role")
        if (roleElem !== undefined && roleElem.jsonType === jsonx.JsonType.JsonString) options.role = roleElem.asString()
        return options
    }
}


/** The clock's type size by role — caption unless the slide asks for more. */
function clockFontSize(theme: SlideTheme, role: DisplayTextRole): int {
    if (role == DisplayTextRole.Display) return theme.displaySize
    if (role == DisplayTextRole.Title) return theme.titleSize
    if (role == DisplayTextRole.Subtitle) return theme.subtitleSize
    if (role == DisplayTextRole.Body) return theme.bodySize
    return theme.captionSize
}

@memo
export function BillboardClock(options: BillboardClockOptions): void {
    const format = parseClockFormat(options.format)
    const theme = currentSlideTheme()
    // startNow: true — otherwise the animation is created paused and the
    // clock freezes at the first rendered time.
    const tick = rememberAnimatedState((): TimeAnimation<string> => periodicAnimation(1000, (_count: long): string => {
        return formatClockDate(new Date(Date.now()), format)
    }), true)
    // A timestamp is a status element, not a headline: it renders at caption
    // size unless the slide asks for more (role), so it never crowds the
    // slide's own type.
    const role = parseDisplayTextRole(options.role)
    Text(tick.value, {
        fontSize: clockFontSize(theme, role),
        color: role == DisplayTextRole.Caption ? theme.textSecondary : theme.textPrimary,
        fontFamily: theme.fontFamily,
    })
}

export class BillboardRotatorOptions extends ComponentCommonOptions {
    children: string[] = []
    dwellMs: int = 8000
    crossfadeMs: int = 600
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardRotatorOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardRotatorOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const childrenElem = jsonElement.tryGetElement("children")
        if (childrenElem !== undefined && childrenElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = childrenElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                if (arr[i].jsonType === jsonx.JsonType.JsonString) options.children.push(arr[i].asString())
            }
        }
        const dwellElem = jsonElement.tryGetElement("dwellMs")
        if (dwellElem !== undefined && dwellElem.jsonType === jsonx.JsonType.JsonNumber) options.dwellMs = dwellElem.tryAsLong()?.toInt() ?? 8000
        const fadeElem = jsonElement.tryGetElement("crossfadeMs")
        if (fadeElem !== undefined && fadeElem.jsonType === jsonx.JsonType.JsonNumber) options.crossfadeMs = fadeElem.tryAsLong()?.toInt() ?? 600
        return options
    }
}

/** Dwell interval holder — remembers the owning scheduler so unmount can clear it. */
class RotatorGuard {
    scheduler: TickerScheduler | undefined = undefined
    timerId: int = 0
}

@memo
export function BillboardRotator(options: BillboardRotatorOptions): void {
    const count = options.children.length
    if (count === 0) return
    if (count === 1) {
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            renderChild(options.children[0])
        }
        return
    }
    const surfaceState = currentSurfaceState()
    const index = rememberMutableState<int>(0)
    const previousIndex = rememberMutableState<int>(0)
    const flip = rememberMutableState<boolean>(true)
    // Own the dwell interval for the component's lifetime: ui_update replaces
    // whole component trees, and an interval keyed only to surface disposal
    // would keep ticking (and writing to dead state) after this slot unmounts.
    const guard = rememberDisposable<RotatorGuard>(
        (): RotatorGuard => {
            const holder = new RotatorGuard()
            const scheduler = SurfaceState.scheduler
            if (scheduler !== undefined) {
                holder.scheduler = scheduler
                holder.timerId = scheduler.setInterval((): void => {
                    if (surfaceState.isDisposed) {
                        scheduler.clearInterval(holder.timerId)
                        return
                    }
                    // The scheduler fires on a dispatcher worker — hop to the
                    // UI thread before touching memo-tracked state.
                    scheduleCallback((): void => {
                        const childCount = options.children.length
                        if (childCount <= 1) return
                        const next = (index.value + 1) % childCount
                        previousIndex.value = index.value < childCount ? index.value : next
                        index.value = next
                        flip.value = !flip.value
                    })
                }, options.dwellMs > 250 ? options.dwellMs : 8000)
            }
            return holder
        },
        (holder?: RotatorGuard) => {
            if (holder !== undefined) {
                holder.scheduler?.clearInterval(holder.timerId)
            }
        }
    )
    const theme = currentSlideTheme()
    // Triangle-wave crossfade: flip toggles each dwell, the transition runs
    // 0→1 or 1→0, and the direction of the opacity pair follows flip — every
    // rotation fades the new child in over the old one.
    const fade = rememberNumberTransition(flip.value, options.crossfadeMs > 0 ? options.crossfadeMs : 1, Easing.EaseInOut)
    ZStack({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
    }) {
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            UseOpacity(flip.value ? 1.0 - fade.value : fade.value)
            renderChild(options.children[previousIndex.value])
        }
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            UseOpacity(flip.value ? fade.value : 1.0 - fade.value)
            renderChild(options.children[index.value])
        }
    }
}
