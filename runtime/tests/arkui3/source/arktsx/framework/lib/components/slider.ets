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
    Orientation,
    Alignment,
    Position,
    position,
    indents,
    Size,
    size,
    Container
} from "../layout"
import {
    MutableState,
    mutableState,
    remember,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import { clamp } from '../utils'
import {
    PointerEvent
} from "arktsx.graphics"
import {
    UseStyle,
    Component,
    UseComponentInfo,
    OnPointerDown,
    OnPointerUp,
    OnPointerDrag,
    OnPointerScroll,
    OnBoundsChange,
    OnResize
} from './component'
import {
    Color
} from '../graphics'
import {
    Style,
    ComponentBoundsChangedEvent
} from "./style"
import {
    ThemeStyle
} from "../theme"

/**
 * An extended style to configure a slider component.
 */
export interface SliderOptions {
    /**
     * The slider orientation.
     * The horizontal (by default) slider changes from left to right, but vertical - from top to bottom.
     */
    // @SuppressWarnings("optional-interface-property")
    orientation?: Orientation
    /**
     * The ability to change a direction of a slider component.
     */
    // @SuppressWarnings("optional-interface-property")
    reversed?: boolean
    /**
     * The first value of a slider.
     * By default 0.
     */
    // @SuppressWarnings("optional-interface-property")
    start?: number
    /**
     * The last value of a slider.
     * By default 100.
     */
    // @SuppressWarnings("optional-interface-property")
    end?: number
    /**
     * The step of changing a slider.
     * By default 1.
     */
    // @SuppressWarnings("optional-interface-property")
    step?: number
    /**
     * Whether to show the step on a slider.
     * By default false.
     */
    // @SuppressWarnings("optional-interface-property")
    showSteps?: boolean
    /**
     * Whether to show a pop-up window with a percentage when the slider changes.
     * By default false.
     */
    // @SuppressWarnings("optional-interface-property")
    showTips?: boolean
    /**
     * Whether the slider reacts to pointer scroll (mouse wheel / trackpad).
     * When false the scroll event is not consumed, so it bubbles to a parent
     * scroll container (e.g. a ScrollableColumn) and the value only changes via
     * an explicit drag. Enabled by default to preserve existing behavior.
     */
    // @SuppressWarnings("optional-interface-property")
    scrollEnabled?: boolean
    /**
     * The thickness of a slider track.
     * By default 4.
     */
    // @SuppressWarnings("optional-interface-property")
    trackThickness?: number
    /**
     * The color of a slider track.
     */
    // @SuppressWarnings("optional-interface-property")
    trackColor?: Color
    /**
     * The radius of a slider handle.
     * By default 8.
     */
    // @SuppressWarnings("optional-interface-property")
    thumbRadius?: number
    /**
     * The color of a slider handle.
     */
    // @SuppressWarnings("optional-interface-property")
    thumbColor?: Color
    /**
     * The color of a slider stroke (from the beginning to the handle).
     * Transparent by default.
     */
    // @SuppressWarnings("optional-interface-property")
    progressColor?: Color
    /**
     * The observer for a slider value change.
     */
    // @SuppressWarnings("optional-interface-property")
    onValueChanged?: (value: number) => void
}

export literal class SliderStyle extends Style implements SliderOptions {
    orientation?: Orientation
    reversed?: boolean
    start?: number
    end?: number
    step?: number
    showSteps?: boolean
    showTips?: boolean
    scrollEnabled?: boolean
    trackThickness?: number
    trackColor?: Color
    thumbRadius?: number
    thumbColor?: Color
    progressColor?: Color
    onValueChanged?: (value: number) => void
}

@memo
function updatePosition(state: SliderState, style: SliderStyle | undefined, size: number, offset: number): number {
    const start = style?.start ?? 0
    const end = style?.end ?? 100
    let position = size * getValueRatio(clamp(state.value, start.toDouble(), end.toDouble()), start.toDouble(), end.toDouble())
    if (style?.reversed === true) {
        position = size - position
    }
    position += offset
    return position
}

@memo
export function SliderControl(
    state: SliderState,
    @memo
    thumb: (position: number, isInDrag: boolean) => void,
    @memo
    track: (trackSize: MutableState<number>, trackOffset: MutableState<number>, position: number) => void,
    style?: SliderStyle
): void {
    const isInDrag = rememberMutableState(false)
    const trackSize = rememberMutableState<number>(0.0)
    const trackOffset = rememberMutableState<number>(0.0)

    let position = updatePosition(state, style, trackSize.value, trackOffset.value)
    track(trackSize, trackOffset, position)
    thumb(position, isInDrag.value)

    OnPointerDown((e: PointerEvent) => {
        e.consume()

        isInDrag.value = true
        const orientation = style?.orientation ?? Orientation.Horizontal
        const isHorizontal = orientation === Orientation.Horizontal

        const step = style?.step ?? 1
        const start = style?.start ?? 0
        const end = style?.end ?? 100
        const realEnd = (Math.floor((end - start) / step)) * step + start

        let pos = isHorizontal ? e.x - e.componentGlobalX : e.y - e.componentGlobalY

        let newValue: number = clamp((pos - trackOffset.value) / trackSize.value, 0.0, 1.0)
        
        if (style?.reversed === true) {
            newValue = 1 - newValue
        }

        newValue = clampToStep(newValue, start, realEnd, step)
        if (newValue !== state.value) {
            state.value = newValue
            style?.onValueChanged?.(newValue)
        }
    })

    OnPointerUp((e: PointerEvent) => {
        e.consume()
        isInDrag.value = false
    })

    OnPointerDrag((e: PointerEvent) => {
        e.consume()
        const orientation = style?.orientation ?? Orientation.Horizontal
        const isHorizontal = orientation === Orientation.Horizontal
       
        const step = style?.step ?? 1
        const start = style?.start ?? 0
        const end = style?.end ?? 100
        const realEnd = (Math.floor((end - start) / step)) * step + start
        
        let pos = isHorizontal ? e.x - e.componentGlobalX : e.y - e.componentGlobalY

        let newValue = clamp((pos - trackOffset.value) / trackSize.value, 0.0, 1.0)
        if (style?.reversed === true) {
            newValue = 1 - newValue
        }
        const newValueInt = clampToStep(newValue, start, realEnd, step)
        if (newValueInt !== state.value) {
            state.value = newValueInt
            style?.onValueChanged?.(newValueInt)
        }
    })

    OnPointerScroll((e: PointerEvent) => {
        // When scroll is disabled, return without consuming so the event
        // bubbles to a parent scroll container; only an explicit drag changes
        // the value. This keeps sliders inside scroll views usable.
        if (style?.scrollEnabled === false) return

        e.consume()

        const step = style?.step ?? 1
        const start = style?.start ?? 0
        const end = style?.end ?? 100
        const realEnd = (Math.floor((end - start) / step)) * step + start
        
        let newValue = state.value + (Math.sign(e.deltaY * (style?.reversed === true ? -1 : 1))) * step
        newValue = clamp(newValue, start, realEnd)
        
        if (newValue !== state.value) {
            state.value = newValue
            style?.onValueChanged?.(newValue)
        }
    })
}

/**
 * The state of a slider.
 */
export class SliderState {
    private _value: MutableState<number>
    constructor(value: number = 0, backing?: MutableState<number>) {
        this._value = backing ?? mutableState(value)
    }

    /**
     * Set the current value of the slider.
     */
    public set value(newValue: number) {
        this._value.value = newValue
    }

    /**
     * Get the current value of the slider.
     */
    public get value(): number {
        return this._value.value
    }
}

/**
 * Creates a slider state.
 *
 * @param value - initial value of the state
 * @returns new slider state
 *
 */
@memo
export function rememberSliderState(value: number): SliderState {
    return remember(() => new SliderState(value))
}

/**
 * Creates a slider state over an existing one, so the slider and whatever else
 * reads that state (e.g. `AnimatedSVG`'s playhead) share a single value instead
 * of mirroring two.
 *
 * @param value - the state to drive and display
 */
@memo
export function rememberSharedSliderState(value: MutableState<number>): SliderState {
    return remember(() => new SliderState(0, value))
}

const areaOffset = 0

/**
 * Slider component, reflecting the state of slider state.
 *
 */
@memo
export function Slider(
    state: SliderState,
    style: SliderStyle = {},
): void {
    Component(style) {
        UseStyle(
            ThemeStyle("Slider")
        )
        UseStyle(
            getSliderThickness(style)
        )
        UseComponentInfo({ name: "Slider" })
        const sliderThickness = rememberMutableState(0.0)
        const sliderGlobalPosition = rememberMutableState(Position.Zero)
        OnBoundsChange((e: ComponentBoundsChangedEvent) => {
            sliderThickness.value = (style.orientation === Orientation.Vertical) ? e.width : e.height
            sliderGlobalPosition.value = position(e.globalX.toFloat(), e.globalY.toFloat())
        })

        const defaultTrackThickness = 4.0
        const thumbRadius = style.thumbRadius ?? Math.ceil(getDefaultThumbDiameter(style.orientation ?? Orientation.Horizontal) / 2.0)
        const touchAreaRadius = thumbRadius + areaOffset
        SliderImpl(
            state,
            style,
            style.trackThickness ?? defaultTrackThickness,
            style.thumbRadius,
            touchAreaRadius,
            Math.ceil(sliderThickness.value / 2.0),
            sliderGlobalPosition.value
        )
    }
}

@memo
function SliderImpl(
    state: SliderState,
    style: SliderStyle,
    trackThickness: number,
    thumbRadius: number | undefined,
    touchAreaRadius: number,
    sliderCenter: number,
    sliderPosition: Position
) {
    SliderControl(state,
        /* thumb */(position: number, isInDrag: boolean) => {
            const areaOffsetX = () => { return position - touchAreaRadius }
            const areaOffsetY = () => { return sliderCenter - touchAreaRadius }
            // Touch area
            Container({
                size: size(touchAreaRadius * 2),
                clippable: false,
            } as Style) {
                if (style.orientation === Orientation.Vertical) {
                    UseStyle({ y: areaOffsetX(), x: areaOffsetY() })
                } else {
                    UseStyle({ x: areaOffsetX(), y: areaOffsetY() })
                }
                UseStyle(
                    ThemeStyle("Slider", "Handle")
                )
                if (isInDrag) {
                    ThemeStyle("Slider", "HandleColor")
                }
                // Thumb
                Container({ }) {
                    if (style?.thumbColor) {
                        UseStyle({
                            color: style.thumbColor
                        })
                    }
                    UseStyle(
                        ThemeStyle("Slider", (style.orientation ?? Orientation.Horizontal) === Orientation.Horizontal ? "HorizontalMarker" : "VerticalMarker")
                    )
                    const radius = thumbRadius
                    if (radius !== undefined && radius != 0.0 && !Double.isNaN(radius)) {
                        UseStyle({
                            // Read the memo parameter in the style callback so the size tracks changes to it.
                            // @SuppressWarnings("nullish-coalescing-always-left")
                            size: size((thumbRadius ?? 0.0) * 2),
                        })
                    }
                }
            }
        },
        /* track */(trackSize: MutableState<number>, trackOffset: MutableState<number>, position: number) => {
            const radius = style.thumbRadius ?? Math.ceil(getDefaultThumbDiameter(style.orientation ?? Orientation.Horizontal) / 2.0)
            Container({
                color: Color.Transparent,
                padding: indents(
                    Math.max(
                        radius - Math.ceil(trackThickness.toDouble() / 2.0), 
                        0.0
                    )
                )
            } as Style) {
                Container({}) {
                    if (style.orientation === Orientation.Vertical) {
                        UseStyle({
                            width: trackThickness
                        })
                    } else {
                        UseStyle({
                            height: trackThickness
                        })
                    }
                    if (style?.trackColor) {
                        UseStyle({
                            color: style.trackColor
                        })
                    }
                    UseStyle(
                        ThemeStyle("Slider", "Track")
                    )
                    OnResize((e: ComponentBoundsChangedEvent) => {
                        trackOffset.value = trackThickness > radius * 2
                            ? Math.ceil(trackThickness / 2) : radius
                        trackSize.value = (style.orientation === Orientation.Vertical ? e.height : e.width)
                            - (trackThickness > radius * 2 ? trackOffset.value * 2 : trackThickness)
                    })
                    // steps
                    // if (style.showSteps) {
                    //     CanvasCore({}, canvas => {
                    //         let step = trackSize.value * (style.step ?? 1) / ((style.end ?? 100) - (style.start ?? 0))
                    //         if (step > 0) {
                    //             const stepsCount = Math.floor(trackSize.value / step)
                    //             const middle = trackThickness / 2
                    //             const radius = Math.min(2, middle)
                    //             const stepColor = Paint.make()
                    //             stepColor.color = 0x1f000000
                    //             let x
                    //             if (style.reversed) {
                    //                 x = trackSize.value + middle
                    //                 step = -step
                    //             } else {
                    //                 x = middle
                    //             }
                    //             const y = middle
                    //             for (let i = 0; i <= stepsCount; ++i) {
                    //                 if (style.orientation === Orientation.Vertical) {
                    //                     canvas.drawCircle(y, x, radius, stepColor)
                    //                 } else {
                    //                     canvas.drawCircle(x, y, radius, stepColor)
                    //                 }
                    //                 x += step
                    //             }
                    //         }
                    //     })
                    // }
                    // progress
                    const progressSize = (): number => { return style.reversed === true
                        ? position >= trackSize.value + trackOffset.value
                            ? 0 : trackSize.value + trackOffset.value + trackThickness - position
                        : position <= trackOffset.value
                            ? 0 : trackThickness > radius * 2
                                ? position + trackOffset.value
                                : position - trackOffset.value + trackThickness
                    }
                    Component({}) {
                        UseStyle(
                            ThemeStyle("Slider", "Progress")
                        )
                        if (style.orientation === Orientation.Vertical) {
                            UseStyle({
                                height: progressSize(),
                                alignment: style.reversed === true ? Alignment.StartBottom : Alignment.StartTop
                            })
                        } else {
                            UseStyle({
                                width: progressSize(),
                                alignment: style.reversed === true ? Alignment.EndTop : Alignment.StartTop
                            })
                        }
                        if (style.progressColor) {
                            UseStyle({
                                color: style.progressColor
                            })
                        }
                    }
                }
            }
        },
        style
    )
}

@memo
function getSliderThickness(style: SliderStyle): Style {
    if (style?.size === undefined) {
        if (style.orientation === Orientation.Vertical) {
            return {
                width: Math.max(
                    style.trackThickness ?? 0,
                    // @SuppressWarnings("implicit-truthiness")
                    style.thumbRadius ? style.thumbRadius! * 2 : getDefaultThumbDiameter(Orientation.Vertical),
                    ThemeStyle("Slider", "Vertical").width ?? 0
                )
            }
        } else {
            return {
                height: Math.max(
                    style.trackThickness ?? 0,
                    // @SuppressWarnings("implicit-truthiness")
                    style.thumbRadius ? style.thumbRadius! * 2 : getDefaultThumbDiameter(Orientation.Horizontal),
                    ThemeStyle("Slider", "Horizontal").height ?? 0
                )
            }
        }
    }
    return {}
}

@memo
function getDefaultThumbDiameter(orientation: Orientation): number {
    const thumbStyle = ThemeStyle("Slider", orientation === Orientation.Horizontal ? "HorizontalMarker" : "VerticalMarker").size ?? Size.Zero
    return orientation === Orientation.Horizontal ? thumbStyle.height : thumbStyle.width
}

function clampToStep(valueRatio: number, min: number, max: number, step: number): number {
    let range = max - min
    let nSteps = valueRatio * range / step
    let closest = Math.round(nSteps) * step + min
    return clamp(closest, min, max)
}

function getValueRatio(value: number, start: number = 0.0, end: number = 100.0): number {
    return clamp((value - start) / (end - start), 0, 1)
}
