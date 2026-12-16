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

import { memo } from 'arkui.incremental.runtime.annotations'
import { remember, rememberMutableState, scheduleCallback, Repeat } from 'arkui.incremental.runtime'
import {
    AmbientTheme,
    Container,
    Column,
    Row,
    SizePolicy,
    Orientation,
    Alignment,
    Style,
    OrientedFlowStyle,
    Swipe,
    SwipeController,
    Styles,
    ThemeStyle,
    UseLayout,
    UseStyle,
    OnClick,
} from "arktsx.ui"
import { A2UIAlign, A2UIDirection, A2UIJustify, WeightedFlowLayout, parseJustify } from "./layout"
import { CatalogComponentCommonOptions, UseA2UIStyle } from "./types"
import { renderChild } from "./renderer"
import { currentSurfaceState } from "./state"
import { getTimestamp } from "arktsx.graphics"

const DEFAULT_SWIPE_DURATION: int = 300
const DEFAULT_CROSSFADE_DURATION: int = 800
const DEFAULT_MIN_DWELL_MS: int = 5000

// ─── SwiperOptions ─────────────────────────────────────────────────

export class SwiperOptions extends CatalogComponentCommonOptions {
    /** Child component IDs. Each child is a slide. */
    slides?: string[]
    /** Optional: Initial selected index (0-based). Clamped to child count. */
    swiperIndex?: number
    /** Optional: Vertical swipe direction (horizontal by default). */
    vertical?: boolean
    /** Optional: Animation duration in ms. Default 300. */
    duration?: number
    /** Optional: Show page indicator dots below the swiper. */
    showIndicator?: boolean
    /** Optional: Transition animation style. 0 = Slide (default), 1 = Crossfade. */
    transition?: number
    /** Optional: Slide content placement along the slide's vertical axis. Default Center. */
    justify?: A2UIJustify
    /** Optional: Minimum dwell time per slide in ms. Default 3000. */
    minDwellMs?: number

    constructor() {
        super()
    }
    constructor(id: string) {
        super(id)
    }

    pushStreamedChild(childId: string): void {
        if (this.slides === undefined) {
            this.slides = []
        }
        const s = this.slides!
        // Skip if already present (e.g. from initial JSON parse)
        for (let i = 0; i < s.length; i++) {
            if (s[i] === childId) return
        }
        s.push(childId)
    }

    /** Create a shallow copy so @memo detects the mutation. */
    clone(): SwiperOptions {
        const copy = new SwiperOptions(this.id)
        copy.accessibility = this.accessibility
        copy.weight = this.weight
        copy.columnSpan = this.columnSpan
        copy.rowSpan = this.rowSpan
        if (this.slides !== undefined) {
            const src = this.slides!
            const dst: string[] = []
            for (let i = 0; i < src.length; i++) {
                dst.push(src[i])
            }
            copy.slides = dst
        }
        copy.swiperIndex = this.swiperIndex
        copy.vertical = this.vertical
        copy.duration = this.duration
        copy.showIndicator = this.showIndicator
        copy.transition = this.transition
        copy.justify = this.justify
        copy.minDwellMs = this.minDwellMs
        return copy
    }

    /** Parse from JSON element following A2UI schema */
    static fromJSON(jsonElement: jsonx.JsonElement): SwiperOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined

        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) return undefined

        const options = new SwiperOptions(commonOptions.id)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional swiperIndex (initial selected index). Validated in render.
        const siElem = jsonElement.tryGetElement("swiperIndex")
        if (siElem !== undefined && siElem.jsonType === jsonx.JsonType.JsonNumber) {
            const raw = siElem.asDouble()
            if (Number.isFinite(raw) && Number.isInteger(raw) && raw >= 0) {
                options.swiperIndex = raw.toInt()
            }
        }

        // Parse optional vertical (swipe direction).
        const vElem = jsonElement.tryGetElement("vertical")
        if (vElem !== undefined) {
            if (vElem.jsonType === jsonx.JsonType.JsonTrue) options.vertical = true
            else if (vElem.jsonType === jsonx.JsonType.JsonFalse) options.vertical = false
        }

        // Parse optional duration (positive, finite).
        const durElem = jsonElement.tryGetElement("duration")
        if (durElem !== undefined && durElem.jsonType === jsonx.JsonType.JsonNumber) {
            const dur = durElem.asDouble()
            if (Number.isFinite(dur) && dur > 0) {
                options.duration = dur
            }
        }

        // Parse optional transition (0 = Slide, 1 = Crossfade).
        const trElem = jsonElement.tryGetElement("transition")
        if (trElem !== undefined && trElem.jsonType === jsonx.JsonType.JsonNumber) {
            const tr = trElem.asDouble()
            if (tr === 0 || tr === 1) {
                options.transition = tr.toInt()
            }
        }

        // Parse optional justify (slide content placement).
        const justifyElem = jsonElement.tryGetElement("justify")
        if (justifyElem !== undefined && justifyElem.jsonType === jsonx.JsonType.JsonString) {
            options.justify = parseJustify(justifyElem.asString())
        }

        // Parse optional minDwellMs (positive integer).
        const mdElem = jsonElement.tryGetElement("minDwellMs")
        if (mdElem !== undefined && mdElem.jsonType === jsonx.JsonType.JsonNumber) {
            const md = mdElem.asDouble()
            if (Number.isFinite(md) && md > 0) {
                options.minDwellMs = md
            }
        }

        // Parse optional showIndicator (boolean).
        const siElem2 = jsonElement.tryGetElement("showIndicator")
        if (siElem2 !== undefined) {
            if (siElem2.jsonType === jsonx.JsonType.JsonTrue) options.showIndicator = true
            else if (siElem2.jsonType === jsonx.JsonType.JsonFalse) options.showIndicator = false
        }

        // Parse optional slides (array of child component IDs).
        const slidesElem = jsonElement.tryGetElement("slides")
        if (slidesElem !== undefined && slidesElem.jsonType === jsonx.JsonType.JsonArray) {
            const slidesArray = slidesElem.asArray()
            const slides: string[] = []
            for (let i = 0; i < slidesArray.length; i++) {
                if (slidesArray[i].jsonType === jsonx.JsonType.JsonString) {
                    slides.push(slidesArray[i].asString())
                }
            }
            if (slides.length > 0) {
                options.slides = slides
            }
        }

        return options
    }
}

// ─── Helpers ───────────────────────────────────────────────────────

/** Clamp a swiperIndex to the valid range [0, count-1]. */
function clampSwiperIndex(index: number, count: int): int {
    if (index < 0) return 0
    if (index >= count) return (count - 1).toInt()
    return index.toInt()
}

// ─── Swiper component ──────────────────────────────────────────────

/**
 * Swiper — swipeable container with animated transitions between children.
 * Each child in `options.slides` becomes a slide.
 */
@memo
export function Swiper(options: SwiperOptions): void {
    UseA2UIStyle(options)

    const childIds: string[] = options.slides ?? []
    const count = childIds.length
    const slideJustify: A2UIJustify = options.justify ?? A2UIJustify.Center
    // Slide layout is invariant for the Swiper's lifetime — create it once so
    // slide builds reuse it instead of allocating a WeightedFlowLayout per slide.
    const slideLayout = remember((): WeightedFlowLayout => new WeightedFlowLayout(
        A2UIDirection.Vertical,
        slideJustify,
        A2UIAlign.Center,
        0
    ))

    // Store childIds in MutableState so scheduleCallback always reads the
    // latest value — closure would capture the stale array from the first
    // @memo evaluation when scheduleCallback re-fires the old callback.
    const childIdsState = rememberMutableState<string[]>([])
    childIdsState.value = childIds

    // Track dot count in MutableState — updated in scheduleCallback after
    // streaming slides arrive, read inline in Row callback for reactivity.
    const dotCountState = rememberMutableState<number>(count)

    const surfaceState = currentSurfaceState()

    // Resolve initial index: saved > swiperIndex option > 0. Clamp to valid range.
    const savedIndex = surfaceState.getTabIndex(options.id)
    let initialIndex: int = savedIndex !== undefined ? savedIndex : 0
    const explicitIndex = options.swiperIndex
    if (explicitIndex !== undefined && savedIndex === undefined) {
        initialIndex = clampSwiperIndex(explicitIndex, Math.max(count, 1).toInt())
    }

    // SwipeController<string> — each view is a child component ID.
    // Created inside remember() so the controller survives @memo re-evaluations
    // while new slides are synced via scheduleCallback below.
    const controller: SwipeController<string> = remember(() => {
        const ctrl = new SwipeController<string>(childIds, {
            initialIndex: initialIndex,
            fadeTo: options.transition === 1 ? 0.0 : undefined,
            slide: options.transition === 1 ? undefined : options.vertical === true ? Orientation.Vertical : Orientation.Horizontal,
            duration: (options.duration !== undefined
                ? options.duration
                : options.transition === 1 ? DEFAULT_CROSSFADE_DURATION : DEFAULT_SWIPE_DURATION) as int,
            onSelect: (idx: int): void => {
                surfaceState.setTabIndex(options.id, idx)
            },
        })
        return ctrl
    })

    // Sync slides into the controller when they arrive (streaming / updateComponents).
    // We read childIdsState.value instead of the closure variable because
    // scheduleCallback may re-invoke the first-registered callback with stale
    // captures — MutableState.value always reflects the latest childIds.
    scheduleCallback(() => {
        const ids = childIdsState.value
        const views = controller.views
        for (let i = 0; i < ids.length; i++) {
            const childId = ids[i]
            let found = false
            for (let j = 0; j < views.length; j++) {
                if (views[j] === childId) {
                    found = true
                    break
                }
            }
            if (!found) {
                controller.append(childId)
            }
        }
        // Update dot count after syncing slides — triggers Row re-render
        // so indicator dots appear reactively on streaming.
        dotCountState.value = ids.length
    })

    // Track last select timestamp for min-dwell enforcement.
    const lastSelectTime = rememberMutableState<number>(0.0)
    const dwellTick = rememberMutableState<int>(0)
    // Read dwellTick inline to subscribe @memo to its changes — scheduleCallback
    // bumps this counter after dwell expires, forcing a re-check.
    const _dwellVersion = dwellTick.value
    // Track which swiperIndex was last applied programmatically, so we don't
    // fight the user after the target slide has been reached.
    const lastAppliedIndex = rememberMutableState<int>(-1)

    // React to programmatic swiperIndex changes (e.g. from sendComponentUpdate).
    // Deferred via scheduleCallback to avoid mutating state during @memo evaluation.
    const targetIndex = options.swiperIndex
    if (targetIndex !== undefined && count > 0) {
        const clamped = clampSwiperIndex(targetIndex, Math.max(count, 1).toInt())
        if (clamped !== controller.selectedIndex && clamped !== lastAppliedIndex.value) {
            const minDwell: number = options.minDwellMs ?? 3000.0
            const elapsed = getTimestamp().toDouble() - lastSelectTime.value
            if (elapsed >= minDwell || lastSelectTime.value === 0.0) {
                scheduleCallback(() => {
                    lastSelectTime.value = getTimestamp().toDouble()
                    lastAppliedIndex.value = clamped
                    controller.select(clamped)
                })
            } else {
                // Dwell hasn't elapsed — bump dwellTick to force @memo to
                // re-evaluate and re-check the elapsed time.
                scheduleCallback(() => {
                    dwellTick.value = dwellTick.value + 1
                })
            }
        }
    }

    // Persist drag-driven selection changes (drag updates selectedIndex directly
    // without firing onSelect). Deferred via scheduleCallback to avoid mutating
    // state during the @memo call-tree update.
    const selectedIndex = controller.selectedIndex
    const lastPersisted = rememberMutableState<int>(selectedIndex)
    if (lastPersisted.value !== selectedIndex) {
        scheduleCallback(() => {
            lastPersisted.value = selectedIndex
            surfaceState.setTabIndex(options.id, selectedIndex)
        })
    }

    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    } as OrientedFlowStyle) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Swipe<string>(controller, (childId: string, _current: boolean): void => {
                // Anchor slide content per justify (default center) — a Wrapped slide
                // inside the full-size slot would otherwise center via the
                // framework's default verticalAlignment
                Column(ThemeStyle("Flow", "Column") as OrientedFlowStyle) {
                    UseLayout(slideLayout)
                    UseStyle({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                    })
                    renderChild(childId)
                }
            })
        }

        // Indicator dots — always render the Row so the layout accounts for it
        // even when slides arrive later via streaming. Without this, the Column
        // computes its height without the indicator bar and won't re-layout
        // when slides (and dots) appear.
        if (options.showIndicator === true) {
            const swiperTheme = ThemeStyle("Swiper")
            const markerStyle = Styles.substyle(swiperTheme, "IndicatorMarker")
            const selectedStyle = Styles.substyle(swiperTheme, "IndicatorSelected")
            Row({
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                contentAlignment: Alignment.Center,
                contentGap: AmbientTheme().spacing.md,
            } as OrientedFlowStyle, () => {
                // Read dotCountState.value inline — updated by scheduleCallback
                // after streaming slides arrive, triggers Row re-render.
                // Read controller.selectedIndex inline so the selected dot
                // updates on every swipe (see koala-memo-repeat-inline memory).
                const n = dotCountState.value
                Repeat(n.toInt(), (i: int) => {
                    const dotSelected = (i === controller.selectedIndex)
                    const style: Style = dotSelected
                        ? (selectedStyle ?? {} as Style)
                        : (markerStyle ?? {} as Style)
                    Container(style) {
                        OnClick(() => { controller.select(i) })
                    }
                })
            })
        }
    }
}
