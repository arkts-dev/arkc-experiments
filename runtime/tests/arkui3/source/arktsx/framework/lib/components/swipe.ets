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
import { Runtime } from "arkruntime";

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ArrayState,
    Easing,
    EasingCurve,
    MutableState,
    RepeatByArray,
    animatedState,
    arrayState,
    constAnimation,
    mutableState,
    numberAnimation,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import { PointerEvent } from 'arktsx.graphics'
import {
    VisualFilters,
    VisualTransforms,
    filters,
    transforms,
} from '../graphics'
import {
    Container,
    Orientation,
    SizePolicy,
} from '../layout'
import { clamp, lerp } from '../utils'
import { Component, UseStyle } from './component'
import { ComponentBoundsChangedEvent, Style } from './style'

/**
 * Behavior and animation settings of {@link Swipe}, shared with {@link SwipeController}.
 *
 * A transition is described by opt-in parts:
 * a **slide**, a **scale change** (`zoomTo`) and an **opacity change** (`fadeTo`).
 * A slide and a scale are two ways to move the view content:
 * a slide translates it, a scale grows it out of one edge and collapses it onto the other,
 * so giving both reaches for the scale, with `slide` choosing the edge it works from.
 * Opacity applies on top of either.
 * Naming none of them gives the default horizontal slide.
 *
 * Swipe gestures are enabled unless `swipeEnabled` is set to `false`,
 * but a drag additionally requires an animation (`duration`),
 * more than one view, and a slide to drive it.
 */
export interface SwipeOptions {
    /**
     * Index of the view selected initially.
     * Wrapped into `[0, viewCount)`, counting from the end when negative. `0` by default.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly initialIndex?: int
    /**
     * The duration of the transition animation in milliseconds.
     * If this option is not defined or it is set to `0`,
     * the selection is applied immediately:
     * no animation runs, `onTransitionEnd` is never called,
     * and swipe gestures are disabled.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly duration?: int
    /**
     * The easing function that specifies the rate of change over time.
     * `Easing.EaseInOut` is used by default.
     * Settling a drag overrides it with `Easing.EaseOut`.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly easing?: EasingCurve
    /**
     * The opacity that the view content fades toward in its hidden state.
     * It is `1` by default, so the opacity of the view content does not change during the transition;
     * `0` fades the outgoing view content out completely,
     * and an out-of-range value is ignored just like `1`.
     * It combines with a scale or a slide: the content fades as it resizes or travels.
     * A static `opacity` or `filters` in this style applies to the view for its whole
     * lifetime and does not animate — use this option for the transition opacity.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly fadeTo?: number
    /**
     * The scale that the view content shrinks toward in its hidden state.
     * It is `1` by default, so the scale of the view content does not change during the transition;
     * `0` shrinks the outgoing view content to nothing,
     * and an out-of-range value is ignored just like `1`.
     * The pivot sits on the edge of the travel:
     * {@link slide} picks the edge, and the centre when it is not named.
     * So the view content grows out of the edge it enters through
     * and collapses onto the edge it leaves through.
     * That pivot is what carries the direction: scaling from one edge and toward the other
     * moves the view content across the viewport on its own, without any slide.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly zoomTo?: number
    /**
     * The direction in which the view content moves out of the viewport during the transition.
     * `Horizontal` (the default when no other option defines the transition) slides it sideways,
     * `Vertical` slides it up or down.
     * With {@link zoomTo} the same direction is expressed
     * through the scale's pivot instead of a slide,
     * so the view content still moves the way this names.
     * Naming it also enables swipe gestures for a transition
     * that would otherwise be fade- or zoom-only.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly slide?: Orientation
    /**
     * Whether to allow swipe gestures to change pages.
     * Set to `false` to require explicit tab-header clicks for navigation.
     * Defaults to `true`.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly swipeEnabled?: boolean
    /**
     * This callback is called before the selection.
     * If it throws, the selection is rejected and the error is logged.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly onSelect?: (index: int) => void
    /**
     * Called once, when the transition animation reaches its target value.
     * Not called when the transition has no animation (duration 0),
     * nor when it is interrupted before reaching the target — by a new selection or by a drag.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly onTransitionEnd?: (index: int) => void
}

const ZeroAnimation = constAnimation(0.0)

/**
 * Views controller, keeping track of all views that could be shown.
 *
 * The selection is a pair of indices plus the signed progress between them:
 * `selectedIndex` is the view the transition is heading to,
 * `previousIndex` the one it is leaving,
 * and `transition` runs from `0` (the selected view fills the viewport)
 * to `±1` (the previous one does).
 * The sign is the direction of the move,
 * negative when the selection goes to a lower index.
 *
 * All of it is reactive state, so a {@link Swipe} reading it re-renders as it changes.
 */
export class SwipeController<View> {
    // Pointer position on the slide axis where the current drag started;
    // NaN while idle, which is exactly what the `dragging` getter reports.
    private _dragInitial = NaN
    private readonly _views: ArrayState<View>
    private readonly _selected: MutableState<int>
    private readonly _previous: MutableState<int>
    private readonly _transition = animatedState(ZeroAnimation, true)
    /** Behavior and animation settings this controller was created with. */
    public readonly options?: SwipeOptions

    /**
     * Creates a new controller over the given views.
     * @param views - all views initially available, in display order
     * @param options - optional behavior and animation settings
     */
    constructor(views: ReadonlyArray<View>, options?: SwipeOptions) {
        const index = normalizeIndex(options?.initialIndex ?? 0, views.length)
        this._views = arrayState(views)
        this._selected = mutableState(index)
        this._previous = mutableState(index)
        this.options = options
    }

    /**
     * Appends the given view to the end of this controller.
     * Never shifts the selection, as the appended position is past it.
     * @param view - a view to be appended to this controller
     */
    append(view: View): void {
        this._views.push(view)
    }

    /**
     * Inserts the given view at the specified position in this controller.
     * Shifts the view currently at that position (if any)
     * and any subsequent views to the right,
     * so that the selection keeps pointing at the same view.
     * @param view - a view to be inserted to this controller
     * @param index - position at which the given view is to be inserted;
     *                one past the last position appends,
     *                and a negative position counts from the end
     * @returns `true` if view was successfully inserted
     */
    insert(view: View, index: int): boolean {
        const length = this._views.length
        if (index < 0) index += length
        if (index < 0 || length < index) return false
        this._views.splice(index, 0, view)
        // an inserted view never becomes selected, so it only pushes the indices up
        const selected = this._selected.value
        if (index <= selected) {
            this._selected.value = selected + 1
        }
        const previous = this._previous.value
        if (index <= previous) {
            this._previous.value = previous + 1
        }
        return true
    }

    /**
     * Removes the view at the specified position in this controller.
     * Shifts any subsequent views to the left,
     * so that the selection keeps pointing at the same view.
     * A removed selected view falls back to its neighbour on the right —
     * or on the left when the removed one was the last.
     * @param index - position of the view to be removed, counting from the end when negative
     * @returns view that was removed from this controller
     */
    remove(index: int): View | undefined {
        const views = this._views.value
        const last = views.length - 1
        if (index < 0) index += last + 1
        if (index < 0 || last < index) return undefined
        const view = views[index]
        this._views.splice(index, 1)
        // A view after the removed one shifts left with it;
        // the removed view itself, when selected,
        // falls back to the one that takes its place — unless it was the last one,
        // which leaves nothing to fall back to and steps back instead.
        const selected = this._selected.value
        if (selected > index || (selected > 0 && selected === index && selected === last)) {
            this._selected.value = selected - 1
        }
        const previous = this._previous.value
        if (previous > index || (previous > 0 && previous === index && previous === last)) {
            this._previous.value = previous - 1
        }
        return view
    }

    /**
     * Select the view at the specified position, animating the transition.
     * Nothing happens while a drag gesture is in progress.
     * @param index - position of the view to be selected, counting from the end when negative
     * @returns `true` if the view at the specified position is selected
     */
    select(index: int): boolean {
        if (this.dragging) return false
        const length = this._views.length
        if (index < 0) index += length
        if (length <= index || index < 0) return false
        const selected = this._selected.value
        if (selected === index) return true
        try {
            this.options?.onSelect?.(index)
            this._selected.value = index
            this._previous.value = selected
            let from = selected > index ? -1.0 : 1.0
            // An interrupted transition resumes from where it is
            // instead of restarting from the opposite end:
            // the distance left to the new target is one minus the progress already made,
            // in the direction of the new selection.
            let transition = this._transition.value
            if (transition !== 0.0) {
                transition += from
                if (-1.0 < transition && transition < 1.0) {
                    from = transition
                }
            }
            this.animate(from)
            return true
        } catch (error) {
            console.error(`SwipeController: onSelect failed — ${error}`)
        }
        return false
    }

    /**
     * Select the view at the next position, wrapping around to the first one at the end.
     * @returns `true` if the next view is selected
     */
    selectNext(): boolean {
        return this.select(this._selected.value + 1)
    }

    /**
     * Select the view at the previous position, wrapping around to the last one at the start.
     * @returns `true` if the previous view is selected
     */
    selectPrevious(): boolean {
        return this.select(this._selected.value - 1)
    }

    /**
     * @returns an array containing all of the views in proper sequence (from first to last)
     */
    get views(): ReadonlyArray<View> {
        return this._views.value
    }

    /**
     * @param index - the position of the view, counting from the end when negative
     * @returns the view at the given index, or `undefined` if there are no views at all
     */
    view(index: int): View | undefined {
        const views = this._views.value
        const length = views.length
        index = normalizeIndex(index, length)
        return index < length ? views[index] : undefined
    }

    /**
     * @returns index of the view the transition is heading to
     */
    get selectedIndex(): int {
        return this._selected.value
    }

    /**
     * @returns index of the view the transition is leaving,
     *          equal to {@link selectedIndex} while no transition is running
     */
    get previousIndex(): int {
        return this._previous.value
    }

    /**
     * @returns signed progress of the transition from the previously selected view to the selected one,
     *          in `-1`..`1`: `0` when the transition has settled or has not started, `±1` once it is over.
     *          The sign is the direction of the move — negative when the selection goes to a lower index.
     *          Read it to drive a transition style; it is always `0` without an animation.
     */
    get transition(): number {
        return this._transition.value
    }

    /**
     * @returns whether the view content is being dragged or not
     */
    get dragging(): boolean {
        return !isNaN(this._dragInitial)
    }

    /**
     * Starts a drag gesture if the controller is configured to allow one,
     * and pauses any ongoing transition animation at its current value.
     * A drag needs an animation (`duration`), more than one view,
     * and a transition that includes a slide for the gesture to drive.
     * Consumes the event if the drag gesture started successfully.
     * @param event - the event to handle
     * @param width - the container width
     * @param height - the container height
     */
    onPointerDown(event: PointerEvent, width: number, height: number): void {
        if (this.options?.swipeEnabled === false || !canSlide(this.options)) return
        const duration = this.options?.duration ?? 0 // now drag allowed only with animation
        if (!this.dragging && duration > 0 && this._views.length > 1) {
            this.options?.slide === Orientation.Vertical
                ? this.onDragStart(event.y, height)
                : this.onDragStart(event.x, width)
            event.consume()
        }
    }

    /**
     * Pins the ongoing transition at its current value
     * and remembers the pointer position the drag is measured from.
     * A transition that was still running has already carried
     * the view content away by `transition` viewports,
     * so the origin moves back by that much.
     * Dragging it then feels exactly as far as it looks.
     * @param pos - the pointer position on the slide axis
     *              (x for horizontal orientation, y for vertical one)
     * @param size - the container size on the same axis
     *               (width for horizontal orientation, height for vertical one)
     */
    private onDragStart(pos: number, size: number) {
        const transition = this._transition.value
        if (transition !== 0.0) {
            this._transition.animation = constAnimation(transition)
            if (size > 0.0) pos -= size * transition
        }
        this._dragInitial = pos
    }

    /**
     * Continues an ongoing drag, moving the transition along with the pointer.
     * Consumes the event if the drag update was handled.
     * @param event - the event to handle
     * @param width - the container width
     * @param height - the container height
     */
    onPointerDrag(event: PointerEvent, width: number, height: number): void {
        if (this.dragging) {
            this.options?.slide === Orientation.Vertical
                ? this.onDragUpdate(event.y, height)
                : this.onDragUpdate(event.x, width)
            event.consume()
        }
    }

    /**
     * @param pos - the pointer position on the slide axis
     *              (x for horizontal orientation, y for vertical one)
     * @param size - the container size on the same axis
     *               (width for horizontal orientation, height for vertical one)
     */
    private onDragUpdate(pos: number, size: number) {
        const offset = pos - this._dragInitial
        if (offset !== 0.0 && size > 0.0) {
            const transition = clamp(offset / size, -1.0, 1.0)
            // Which view is being dragged into the viewport is decided
            // when the drag crosses over to the other side of the settled state:
            // dragging backwards brings in the one before the selection,
            // forwards the one after it.
            // Both wrap around, as the views are a cycle.
            if (transition > 0.0) {
                if (this._transition.value <= 0.0) {
                    const index = this._selected.value - 1 // previous view
                    this._previous.value = index < 0 ? this._views.length - 1 : index
                }
            } else if (transition < 0.0) {
                if (this._transition.value >= 0.0) {
                    const index = this._selected.value + 1 // next view
                    this._previous.value = index >= this._views.length ? 0 : index
                }
            }
            this._transition.animation = constAnimation(transition)
        }
    }

    /**
     * Ends an ongoing drag, settling onto one of the two views the transition runs between.
     * Consumes the event if the drag finish was handled.
     * @param event - the event to handle
     * @param width - the container width
     * @param height - the container height
     */
    onPointerUp(event: PointerEvent, width: number, height: number): void {
        if (this.dragging) {
            this.options?.slide === Orientation.Vertical
                ? this.onDragFinish(event.y, height)
                : this.onDragFinish(event.x, width)
            event.consume()
        }
    }

    /**
     * @param pos - the pointer position on the slide axis
     *              (x for horizontal orientation, y for vertical one)
     * @param size - the container size on the same axis
     *               (width for horizontal orientation, height for vertical one)
     */
    private onDragFinish(pos: number, size: number) {
        const offset = pos - this._dragInitial
        this._dragInitial = NaN
        let transition = size > 0.0 ? clamp(offset / size, -1.0, 1.0) : 0.0
        // Dragged past the threshold: settle on the view that was coming in.
        // It takes over as the selected one,
        // and the transition continues from the far end of the cycle,
        // so the animation runs the short way back rather than
        // all the way through the view content that is already on screen.
        if (transition < -0.3) {
            transition += 1.0
            const index = this._selected.value
            this._selected.value = this._previous.value
            this._previous.value = index
        } else if (transition > 0.3) {
            transition -= 1.0
            const index = this._selected.value
            this._selected.value = this._previous.value
            this._previous.value = index
        }
        this.animate(transition, Easing.EaseOut)
    }

    /**
     * Runs the transition from the current one to `from`.
     * Without an animation (`duration`) the transition snaps to whichever end is zero —
     * the current value when it already is, and otherwise the selected view,
     * so that no half-finished state is left behind.
     * @param from - the transition value to animate to, in `-1`..`1`
     * @param easing - overrides the easing from the options
     */
    private animate(from: number, easing?: EasingCurve) {
        const duration = this.options?.duration ?? 0
        if (duration > 0) {
            this._transition.animation = numberAnimation({
                duration: Double.toInt(duration * (from < 0.0 ? -from : from)),
                easing: easing ?? this.options?.easing ?? Easing.EaseInOut,
                onEnd: (): void => { this.options?.onTransitionEnd?.(this._selected.value) },
            }, 0.0, from)
        } else if (this._transition.value !== 0) {
            this._transition.animation = ZeroAnimation
        }
    }
}

/**
 * Displays a single view of the {@link SwipeController}, animating the switch between views.
 *
 * The views are a cycle, and the view content is always full-size and clipped.
 * Every view content is styled from the same transition value,
 * each resolving it against its own end of the transition.
 * With the transition settled there is only the selected view on screen;
 * while it runs there are two — see {@link views2}.
 *
 * @param controller - the views to display and the behavior of the transition between them
 * @param content - renders the content of the given view;
 *                  the `current` flag tells whether it is the selected one,
 *                  and is `true` for exactly one view per frame
 */
@memo
export function Swipe<View>(controller: SwipeController<View>, @memo content: (view: View, current: boolean) => void): void {
    const width = rememberMutableState(0.0)
    const height = rememberMutableState(0.0)
    Component({
        onPointerDown: (event: PointerEvent) => { controller.onPointerDown(event, width.value, height.value) },
        onPointerDrag: (event: PointerEvent) => { controller.onPointerDrag(event, width.value, height.value) },
        onPointerUp: (event: PointerEvent) => { controller.onPointerUp(event, width.value, height.value) },
        onResize: (event: ComponentBoundsChangedEvent) => {
            width.value = event.width
            height.value = event.height
        },
    }) {
        RepeatByArray<View>(views(controller), hash<View>, (view: View, index: int) => {
            // Keyed by the view itself, not by its position: a view keeps its rendered content
            // while it moves from one end of the transition to the other.
            Container({ clippable: true }) {
                content(view, index === 0)
                UseStyle({ sizePolicy: SizePolicy.Stretched })
                // Each view content resolves the shared transition against its own end of it,
                // `views2` puts the selected view first.
                let transition = controller.transition
                if (transition !== 0.0) {
                    if (index !== 0) transition += transition > 0.0 ? -1.0 : 1.0
                    UseStyle(transitionStyle(transition, width.value, height.value, controller.options))
                }
            }
        })
    }
}

function hash<View>(view: View, _: int): int {
    return Runtime.getHashCodeByValue(view).toInt()
}

/**
 * Whether the transition includes a slide of the view content, and so whether a swipe
 * gesture can drive it. False only for a config that names no slide direction while
 * another option such as `fadeTo` or `zoomTo` already describes the transition on its own.
 */
function canSlide(options?: SwipeOptions): boolean {
    return options?.slide !== undefined || (options?.fadeTo === undefined && options?.zoomTo === undefined)
}

/**
 * Wraps an arbitrary index into `[0, length)`,
 * counting from the end when negative,
 * so that the views behave as a cycle.
 */
function normalizeIndex(index: int, length: int): int {
    if (length <= 0) return 0
    index %= length
    return index < 0 ? index + length : index
}

/**
 * The views whose content to render for the current state of the controller:
 * just the selected one while the transition is settled,
 * and both ends of it while it runs.
 */
@memo
function views<View>(controller: SwipeController<View>): ReadonlyArray<View> {
    return controller.transition === 0.0 ? views1(controller) : views2(controller)
}

/**
 * The view content of the selected view alone.
 */
@memo
function views1<View>(controller: SwipeController<View>): ReadonlyArray<View> {
    const views = controller.views
    if (views.length === 0) return views
    const selected = normalizeIndex(controller.selectedIndex, views.length)
    return [views[selected]]
}

/**
 * The view content of the selected view first,
 * followed by that of the one it is replacing, while they cross over.
 * A single view stays alone when both indices land on it — a transition
 * that wraps the whole way around the cycle passes through that state,
 * and sliding a view away from itself would leave the viewport empty.
 */
@memo
function views2<View>(controller: SwipeController<View>): ReadonlyArray<View> {
    const views = controller.views
    if (views.length === 0) return views
    const selected = normalizeIndex(controller.selectedIndex, views.length)
    const previous = normalizeIndex(controller.previousIndex, views.length)
    return selected === previous ? [views[selected]] : [views[selected], views[previous]]
}

/**
 * The transition style of a single view content,
 * addressed by its own copy of the transition value:
 * the selected view carries `transition`,
 * the one it replaces the remaining `±1` to the other end of the cycle,
 * and both interpolate from the visible state toward the hidden one.
 *
 * A slide moves the view content out of the viewport,
 * so the copy reads as a position — `0` for the selected view in place,
 * `±1` for a hidden one exactly one viewport away.
 * Opacity and scale have no sign to carry that direction,
 * so they read the same copy as a progress instead.
 */
function transitionStyle(transition: number, width: number, height: number, options?: SwipeOptions): Style {
    let x = 0.0
    let y = 0.0
    let filter: VisualFilters | undefined = undefined
    let transform: VisualTransforms | undefined = undefined

    const fadeTo = options?.fadeTo ?? 1.0
    if (0.0 <= fadeTo && fadeTo < 1.0) {
        const opacity = lerp(transition < 0.0 ? -transition : transition, 1.0, fadeTo)
        filter = filters().opacity(opacity)
    }
    const zoomTo = options?.zoomTo ?? 1.0
    if (0.0 <= zoomTo && zoomTo < 1.0) {
        const scale = lerp(transition < 0.0 ? -transition : transition, 1.0, zoomTo).toFloat()
        // Growing content has to clear the edge it enters through:
        // dragging forward puts the incoming view at the far edge,
        // dragging backward at the near one.
        // Without a slide direction there is no travel,
        // so the scale centers on the viewport.
        if (options?.slide === Orientation.Vertical) {
            transform = transforms().scale({ x: scale, y: scale, pivotY: Double.toFloat(transition < 0.0 ? 0.0 : height) })
        } else if (options?.slide === Orientation.Horizontal) {
            transform = transforms().scale({ x: scale, y: scale, pivotX: Double.toFloat(transition < 0.0 ? 0.0 : width) })
        } else {
            transform = transforms().scale({ x: scale, y: scale })
        }
    } else if (canSlide(options)) {
        // The viewport size is unknown until the first resize,
        // and an unmeasured view sits at `0` either way.
        // Leave it there rather than sliding it by a bogus size.
        if (options?.slide === Orientation.Vertical) {
            if (height > 0.0) y = transition * height
        } else {
            if (width > 0.0) x = transition * width
        }
    }
    return { x: x, y: y, filters: filter, transforms: transform }
}
