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
import {
    Component,
    UseStyle,
    OnPointerDown,
    OnClick,
    OnBoundsChange,
    ThemeStyle,
    SizePolicy,
    Container,
    Column,
    Text as ArkText,
    Color,
    Layer,
    OrderType,
    Alignment,
    ComponentBoundsChangedEvent,
    transforms,
    indents,
} from "arktsx.ui"
import { CatalogComponentCommonOptions, UseA2UIStyle } from "./types"
import { renderChild } from "./renderer"
import { currentSurfaceState } from "./state"
import {
    PointerEvent,
    Rectangle,
} from "arktsx.graphics"
import {
    rememberMutableState,
    rememberMutableAnimatedState,
    RunEffect,
    animation,
    constAnimation,
    Easing,
} from "arkui.incremental.runtime"

export class ModalOptions extends CatalogComponentCommonOptions {
    /** Optional: Component ID of the trigger element rendered inside the modal. */
    trigger: string
    /** Optional: Component ID of the modal content. Falls back to the `child` reference. */
    content: string
    /** Optional: Render the modal open on first paint (e.g. for static showcases). */
    openInitially: boolean
    /** Optional: Event name that closes the modal (e.g. "dismiss_modal"), paired with `trigger`. */
    dismissTrigger: string

    constructor() {
        super()
        this.trigger = ""
        this.content = ""
        this.openInitially = false
        this.dismissTrigger = ""
    }

    constructor(id: string, trigger: string, content: string) {
        super(id)
        this.trigger = trigger
        this.content = content
        this.openInitially = false
        this.dismissTrigger = ""
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): ModalOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // trigger is optional: component ID rendered inside the modal. Defaults to empty.
        let trigger = ""
        const triggerElem = jsonElement.tryGetElement("trigger")
        if (triggerElem !== undefined && triggerElem.jsonType === jsonx.JsonType.JsonString) {
            trigger = triggerElem.asString()
        }

        // content is optional: component ID of the modal content. The standard A2UI
        // `child` reference is accepted as a fallback so a modal declared as
        // {"child": "modalContent"} still renders its content without a `content` field.
        let content = ""
        const contentElem = jsonElement.tryGetElement("content")
        if (contentElem !== undefined && contentElem.jsonType === jsonx.JsonType.JsonString) {
            content = contentElem.asString()
        } else {
            const childElem = jsonElement.tryGetElement("child")
            if (childElem !== undefined && childElem.jsonType === jsonx.JsonType.JsonString) {
                content = childElem.asString()
            }
        }

        // openInitially is optional: render the modal open on first paint (static showcases).
        let openInitially = false
        const openElem = jsonElement.tryGetElement("openInitially")
        if (openElem !== undefined) {
            const oe = openElem
            const jt = oe.jsonType
            if (jt === jsonx.JsonType.JsonTrue || jt === jsonx.JsonType.JsonFalse) {
                openInitially = oe.asBoolean()
            }
        }

        // dismissTrigger is optional: event name that closes the modal.
        let dismissTrigger = ""
        const dismissElem = jsonElement.tryGetElement("dismissTrigger")
        if (dismissElem !== undefined && dismissElem.jsonType === jsonx.JsonType.JsonString) {
            dismissTrigger = dismissElem.asString()
        }

        const options = new ModalOptions(commonOptions.id, trigger, content)
        options.openInitially = openInitially
        options.dismissTrigger = dismissTrigger
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

@memo
export function Modal(
    options: ModalOptions,
    @memo
    trigger?: () => void,
    @memo
    content?: () => void
): void {
    renderBottomSheet(options, trigger, content)
}

// === CENTERED CARD (original behavior, dead code for now) ===
@memo
function renderCard(
    options: ModalOptions,
    @memo trigger?: () => void,
    @memo content?: () => void
): void {
    const triggered = rememberMutableState<boolean>(options.openInitially === true)

    Component({ sizePolicy: SizePolicy.Wrapped }) {
        UseA2UIStyle(options)

        OnClick((event: PointerEvent) => {
            triggered.value = true
        })
        const fire = trigger
        if (fire !== undefined) {
            fire()
        } else {
            renderChild(options.trigger)
        }

        if (triggered.value) {
            const contentBounds = rememberMutableState(Rectangle.makeEmpty())

            Layer({
                modal: true,
                orderType: OrderType.OnTop,
            }) {
                Container({
                    sizePolicy: SizePolicy.Stretched,
                    color: Color.Black.withAlpha(128),
                    padding: indents(20),
                }) {
                    OnPointerDown((event: PointerEvent) => {
                        if (!contentBounds.value.contains(event.x.toFloat(), event.y.toFloat())) {
                            triggered.value = false
                        }
                    })

                    Column({
                        alignment: Alignment.Center,
                        sizePolicy: SizePolicy.Wrapped,
                    }) {
                        UseStyle(ThemeStyle("Modal"))

                        OnBoundsChange((event: ComponentBoundsChangedEvent) => {
                            contentBounds.value = Rectangle.makeXYWH(
                                event.globalX.toFloat(),
                                event.globalY.toFloat(),
                                event.width.toFloat(),
                                event.height.toFloat()
                            )
                        })

                        Container({
                            alignment: Alignment.RightTop,
                            sizePolicy: SizePolicy.Wrapped,
                            hoverable: true,
                        }) {
                            OnClick((event: PointerEvent) => {
                                triggered.value = false
                            })
                            ArkText("✕")
                        }

                        const renderContent = content
                        if (renderContent !== undefined) {
                            renderContent()
                        } else {
                            renderChild(options.content)
                        }
                    }
                }
            }
        }
    }
}

// === BOTTOM SHEET (slider mode) ===
@memo
function renderBottomSheet(
    options: ModalOptions,
    @memo trigger?: () => void,
    @memo content?: () => void
): void {
    // A modal with a `trigger` event opens on click (not on initial load); openInitially
    // only auto-opens static showcases that have no trigger event.
    const initiallyOpen = options.openInitially === true && options.trigger.length === 0
    const triggered = rememberMutableState<boolean>(initiallyOpen)
    const showOverlay = rememberMutableState<boolean>(initiallyOpen)
    const openAnimStarted = rememberMutableState<boolean>(initiallyOpen)
    const closeAnimStarted = rememberMutableState<boolean>(false)

    // Slide animation: 0 = hidden, 1 = fully shown.
    const progress = rememberMutableAnimatedState<number>(initiallyOpen ? 1 : 0, (from: number, to: number) => {
        if (to == 1 && to > from) {
            return animation({ duration: 300, easing: Easing.EaseOut }, Easing.Linear, Math.max(0, 1 - to + from))
        }
        if (to == 0 && to < from) {
            return animation({ duration: 250, easing: Easing.EaseIn }, Easing.LinearReversed, Math.max(0, 1 + to - from))
        }
        return constAnimation(to)
    })

    // Register this modal's `trigger` event name → the stable `triggered` MutableState,
    // so a Button action firing the event opens the modal locally. Dismiss is via backdrop.
    currentSurfaceState().registerModalTrigger(options.trigger, triggered)

    RunEffect(triggered.value, (value: boolean) => {
        if (value) {
            showOverlay.value = true
            openAnimStarted.value = false
            closeAnimStarted.value = false
        } else {
            // Begin the close animation; the progress RunEffect hides the overlay when it ends.
            closeAnimStarted.value = true
            progress.value = 0
        }
    })

    // Track close animation completion
    RunEffect(progress.value, (value: number) => {
        if (closeAnimStarted.value && showOverlay.value && value <= 0) {
            showOverlay.value = false
            closeAnimStarted.value = false
        }
    })

    Component({ sizePolicy: SizePolicy.Wrapped }) {
        UseA2UIStyle(options)

        // === TRIGGER (scoped to own Container so overlay clicks don't bubble here) ===
        Container({ sizePolicy: SizePolicy.Wrapped }) {
            OnClick((event: PointerEvent) => {
                triggered.value = true
            })
            const fire = trigger
            if (fire !== undefined) {
                fire()
            } else {
                renderChild(options.trigger)
            }
        }

        // === BOTTOM SHEET OVERLAY ===
        if (showOverlay.value) {
            const screenHeight = rememberMutableState(800)
            const sheetHeight = screenHeight.value.toDouble() * 0.75

            Layer({
                modal: true,
                orderType: OrderType.OnTop,
            }) {
                // Full-screen backdrop with animated opacity
                Container({
                    sizePolicy: SizePolicy.Stretched,
                    color: Color.Black.withAlpha((128 * progress.value).toInt()),
                    consumeEvents: true,
                    hoverable: true,
                }) {
                    // Track screen height and start open animation after first layout
                    OnBoundsChange((event: ComponentBoundsChangedEvent) => {
                        screenHeight.value = event.height.toInt()
                        if (!openAnimStarted.value) {
                            openAnimStarted.value = true
                            progress.value = 1
                        }
                    })

                    // Close on backdrop click (OnClick won't fire for clicks on sheet panel children)
                    OnClick((event: PointerEvent) => {
                        triggered.value = false
                        closeAnimStarted.value = true
                        progress.value = 0
                    })

                    // Sheet panel — positioned via translateY (top-aligned, pushed down to bottom)
                    Container({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Fixed,
                        height: sheetHeight.toInt(),
                        transforms: transforms().translateAt(
                            0,
                            (screenHeight.value.toDouble() * (1 - 0.75 * progress.value)).toFloat()
                        ),
                        consumeEvents: true,
                        hoverable: true,
                    }) {
                        UseStyle(ThemeStyle("Modal"))

                        // Keep sheet in hit-test chain so consumeEvents stops propagation to backdrop
                        OnPointerDown((_event: PointerEvent) => {})

                        // Content area
                        const renderContent = content
                        if (renderContent !== undefined) {
                            renderContent()
                        } else {
                            renderChild(options.content)
                        }
                    }
                }
            }
        }
    }
}
