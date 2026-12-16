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
import { MutableState } from "arkui.incremental.runtime"
import { PointerEvent, Rectangle, KeyboardEvent, Key, MouseEventButton } from "arktsx.graphics"
import { Alignment, position, Position } from "../layout"
import { OnClick, OnKeyDown, UseStyle } from "../components/component"
import { CurrentWindowSize } from "../window/appWindow"

/**
 * Placement of a dropdown relative to its anchor.
 *
 * Encodes both the side (Top/Bottom) and horizontal alignment (Start/Center/End)
 * in a single value — no way to create an invalid combination.
 */
export enum Placement {
    BottomStart,
    Bottom,
    BottomEnd,
    TopStart,
    Top,
    TopEnd,
}

/**
 * Dismiss mode for overlay components.
 *
 * - OutsideContent: dismiss when pointer is outside the overlay content bounds (Popup default).
 * - AnyClick: dismiss on any pointer down event (ContextMenu default).
 */
export enum DismissMode {
    OutsideContent,
    AnyClick,
}

/**
 * Common options for overlay components (Popup, Dropdown, ContextMenu, etc.).
 */
export interface OverlayOptions {
    /**
     * If true, the overlay is modal — consumes events and doesn't pass them through to lower layers.
     */
    // @SuppressWarnings("optional-interface-property")
    modal?: boolean
    /**
     * Called when the overlay should be dismissed (e.g. click outside, Escape key).
     */
    // @SuppressWarnings("optional-interface-property")
    onClose?: () => void
    /**
     * Controls when the overlay is dismissed on pointer events.
     * See {@link DismissMode} for available strategies.
     */
    // @SuppressWarnings("optional-interface-property")
    dismissMode?: DismissMode
    /** If set, only clicks with this mouse button trigger dismiss. */
    // @SuppressWarnings("optional-interface-property")
    dismissButton?: MouseEventButton
    // TODO: animationDuration?: number — fade animation support
}

/**
 * Parameters for {@link UseOverlayPosition}.
 *
 * Three mutually exclusive positioning modes are supported. When more than one
 * is set, the **priority** is:
 *
 * 1. **alignment** — BoxLayout-based alignment on the full-screen surface.
 *    When set, all other positioning fields are ignored. Popup calls
 *    {@link Layouts.Box} before this.
 *
 * 2. **position**  — explicit screen coordinates (x, y). Clamped to screen
 *    edges with the given margin. When set, anchor/placement are ignored.
 *    Used by fixed-position popups and draggable popups (position updates
 *    during drag and re-triggers positioning via {@link @memo} reactivity).
 *
 * 3. **placement** + **anchorBounds** — anchor-relative positioning using the
 *    {@link Placement} enum. Optionally flipped when there is not enough space
 *    on the preferred side (`flipEnabled`). Used by Dropdown and ContextMenu.
 */
export interface PopupPositionParams {
    // --- Anchor-based positioning ---
    /** Bounds of the anchor element in global coordinates. */
    // @SuppressWarnings("optional-interface-property")
    anchorBounds?: Rectangle
    /** Preferred placement relative to the anchor. Only used when alignment
     *  and position are both undefined. */
    // @SuppressWarnings("optional-interface-property")
    placement?: Placement
    /** Minimum margin from screen edges. Default: 0. */
    // @SuppressWarnings("optional-interface-property")
    margin?: float
    /** If true, automatically flip placement when insufficient space.
     *  Only applies to anchor-based positioning. Default: false. */
    // @SuppressWarnings("optional-interface-property")
    flipEnabled?: boolean

    // --- Content size (required for clamping) ---
    /** Measured width of the popup content (0 if not yet measured). */
    contentWidth: number
    /** Measured height of the popup content (0 if not yet measured). */
    contentHeight: number

    // --- Explicit positioning ---
    /** Explicit screen position. When set, anchor/placement are ignored.
     *  Clamped to screen edges with the given margin. */
    // @SuppressWarnings("optional-interface-property")
    position?: Position

    // --- Alignment-based positioning ---
    /** When set, overrides ALL other positioning modes — the overlay is
     *  placed by BoxLayout alignment on the full-screen surface. */
    // @SuppressWarnings("optional-interface-property")
    alignment?: Alignment
}


/** Flips a placement vertically while preserving horizontal alignment. */
function flipPlacement(placement: Placement): Placement {
    switch (placement) {
        case Placement.BottomStart: return Placement.TopStart
        case Placement.Bottom: return Placement.Top
        case Placement.BottomEnd: return Placement.TopEnd
        case Placement.TopStart: return Placement.BottomStart
        case Placement.Top: return Placement.Bottom
        case Placement.TopEnd: return Placement.BottomEnd
        default: return placement
    }
}

function clamp(value: float, min: float, max: float): float {
    if (isNaN(value)) return min
    if (value < min) return min
    if (value > max) return max
    return value
}

/**
 * Convenience dispatcher that delegates to the appropriate positioning
 * function based on which fields are set. {@link PopupPositionParams}.
 *
 * **Priority (highest first):**
 * 1. `params.alignment` → BoxLayout-based, full-screen surface
 * 2. `params.position`   → explicit (x, y), clamped to screen edges
 * 3. `params.placement`  → anchor-relative, optionally flipped
 *
 * Only ONE mode should be set. When multiple are present, the highest-priority
 * mode wins silently — lower-priority fields are ignored.
 */
@memo
export function UseOverlayPosition(
    params: PopupPositionParams
): void {
    if (params.alignment !== undefined) {
        UseStyle({ alignment: params.alignment! })
    } else if (params.position !== undefined) {
        UseOverlayExplicitPosition(
            params.position!,
            params.contentWidth,
            params.contentHeight,
            params.margin
        )
    } else if (params.placement !== undefined) {
        UseAnchorPosition(
            params.placement!,
            params.contentWidth,
            params.contentHeight,
            params.margin,
            params.anchorBounds,
            params.flipEnabled
        )
    } else {
        // Default: place at origin when no positioning strategy is provided
    }
}

/**
 * Positions the overlay at explicit screen coordinates with edge clamping.
 *
 * Use for fixed-position popups ({@link PopupStyle.position}) and draggable popups
 * (the mutable position updates during drag and re-triggers this function via
 * {@link @memo} reactivity).
 *
 * @param targetPosition - target screen position
 * @param contentWidth  - measured content width (0 is ok — clamping degrades gracefully)
 * @param contentHeight - measured content height (0 is ok)
 * @param margin        - minimum margin from screen edges, default 0
 */
@memo
function UseOverlayExplicitPosition(
    targetPosition: Position,
    contentWidth: number,
    contentHeight: number,
    margin?: float
): void {
    const marginValue = margin ?? 0
    const x = clamp(targetPosition.x, marginValue, (CurrentWindowSize().width - marginValue - contentWidth).toFloat())
    const y = clamp(targetPosition.y, marginValue, (CurrentWindowSize().height - marginValue - contentHeight).toFloat())
    UseStyle({
        x: x,
        y: y,
        position: position(x, y)
    })
}

@memo
function UseAnchorPosition(
    placement: Placement,
    contentWidth: double,
    contentHeight: double,
    margin: float = 0,
    anchorBounds?: Rectangle,
    flipEnabled?: boolean
): void {
    const screenWidth = CurrentWindowSize().width.toFloat()
    const screenHeight = CurrentWindowSize().height.toFloat()

    let actualAnchor = anchorBounds ?? Rectangle.makeXYWH(0, 0, screenWidth, screenHeight)
    let actualPlacement: Placement = placement
    if (flipEnabled === true) {
        switch (placement) {
            case Placement.BottomStart:
            case Placement.Bottom:
            case Placement.BottomEnd:
                // Preferred Bottom — flip to Top if not enough space below
                const bottomY = (actualAnchor.bottom + margin).toFloat()
                if ((bottomY + contentHeight).toFloat() > (screenHeight - margin)) {
                    const topY = (actualAnchor.top - margin - contentHeight).toFloat()
                    if (topY >= margin) {
                        actualPlacement = flipPlacement(placement)
                    }
                }
                break;
            case Placement.TopStart:
            case Placement.Top:
            case Placement.TopEnd:
                // Preferred Top — flip to Bottom if not enough space above
                const topY = (actualAnchor.top - margin - contentHeight).toFloat()
                if (topY < margin) {
                    const bottomY = (actualAnchor.bottom + margin).toFloat()
                    if ((bottomY + contentHeight).toFloat() <= (screenHeight - margin)) {
                        actualPlacement = flipPlacement(placement)
                    }
                }
                break;
            default:
                break;
        }

        // todo: add flip for horizontal component (e.g. horizontal dropdown)
    }

    // Calculate clamped width for x-positioning
    const availableWidth = screenWidth - margin * 2
    let clampedWidth: float = contentWidth.toFloat()
    if (clampedWidth > availableWidth) {
        clampedWidth = availableWidth
    }

    // Calculate x based on placement's horizontal alignment
    let x: float = 0
    switch (actualPlacement) {
        case Placement.BottomEnd:
        case Placement.TopEnd:
            x = (actualAnchor.right - clampedWidth).toFloat()
            break;
        case Placement.Bottom:
        case Placement.Top:
            x = (actualAnchor.left + (actualAnchor.width - clampedWidth) / 2).toFloat()
            break;
        default:
            x = actualAnchor.left
            break;
    }

    // Clamp x to screen bounds
    if ((x + clampedWidth).toFloat() > (screenWidth - margin)) {
        x = (screenWidth - margin - clampedWidth).toFloat()
    }
    if (x < margin) {
        x = margin
    }

    // Calculate y based on side
    let y: float = 0
    switch (actualPlacement) {
        case Placement.TopStart:
        case Placement.Top:
        case Placement.TopEnd:
            y = (actualAnchor.top - margin - contentHeight).toFloat()
            if (y < margin) {
                y = margin
            }
            break;
        case Placement.BottomStart:
        case Placement.Bottom:
        case Placement.BottomEnd:
            y = (actualAnchor.bottom + margin).toFloat()
            if ((y + contentHeight).toFloat() > (screenHeight - margin)) {
                y = (screenHeight - margin - contentHeight).toFloat()
            }
            break;

        default:
            break;
    }

    UseStyle({
        x: x,
        y: y,
        position: position(x, y)
    })
}

/**
 * Sets up a unified dismiss handler for overlay components.
 *
 * Attaches {@link OnClick} to the current component (typically a LayeredPaneNode)
 * and calls `opts.onClose()` according to the chosen {@link DismissMode}.
 * Also attaches {@link OnKeyDown} for Escape key dismissal.
 *
 * Uses OnClick (synthesised from PointerUp) rather than OnPointerDown so that
 * child components receive their OnClick handlers before the overlay dismisses.
 *
 * ## Event handler ordering contract (leaf→root bubbling)
 *
 * The framework dispatches events from the deepest hovered node up to the root
 * (leaf→root / bubbling). The {@link LayeredPaneNode} is the root of each layer,
 * so its handlers fire LAST:
 *
 * 1. **beforeAnyPointerEvents** — pre-processor (can reorder or cancel events)
 * 2. **User onClick / onPointerDown** — handlers passed via {@link Style}
 * 3. **Component-internal handlers** — e.g., ComboBox toggle, menu item select
 * 4. **System dismiss handler** — this function's OnClick (fires LAST)
 * 5. **onCustomGesture** — post-processor
 *
 * Because the system dismiss fires last, a user handler can call
 * `event.consume()` to prevent the overlay from being dismissed.
 *
 * @param options       - overlay options (onClose, dismissMode, etc.)
 * @param contentBounds - mutable rectangle tracking the overlay content's global bounds
 */
@memo
export function UseOverlayDismiss(
    contentBounds: MutableState<Rectangle>,
    options?: OverlayOptions,
): void {
    const mode = options?.dismissMode ?? DismissMode.OutsideContent
    const button = options?.dismissButton
    OnClick((event: PointerEvent) => {
        if (button !== undefined && event.button != button) return
        const boundsEmpty = contentBounds.value.width == 0 && contentBounds.value.height == 0
        if (!boundsEmpty) {
            let shouldDismiss = false
            if (mode == DismissMode.AnyClick) {
                shouldDismiss = true
            } else {
                const inside = contentBounds.value.contains(event.x.toFloat(), event.y.toFloat())
                shouldDismiss = !inside
            }
            if (shouldDismiss) {
                options?.onClose?.()
                event.consume()
            }
        }
    })

    OnKeyDown((event: KeyboardEvent) => {
        if (event.key == Key.Escape) {
            event.consume()
            options?.onClose?.()
        }
    })
}
