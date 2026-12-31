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
    Rect,
    RectExt,
    Canvas,
    Paint,
    Path,
    PaintMode,
    PointerEvent,
} from "arktsx.graphics"
import {
    rememberMutableState,
    MutableState,
    mutableState,
    NodeAttach,
    scheduleCallback,
} from "arkui.incremental.runtime"
import {
    Position,
    Size,
    size,
    Indents,
} from "../layout"
import {
    Component,
    ComponentNode,
    UseStyle,
    OnPointerDown,
    OnPointerUp,
    OnPointerDrag,
    OnBoundsChange
} from "./component"
import { ComponentType } from "./types"
import {
    Style,
    ComponentBoundsChangedEvent,
} from "./style"
import {
    Drawer,
    ComponentDrawer
} from "../render"

import { TextFieldState } from "./textFieldState"

const MENU_BOTTOM_GAP = 5

export enum KnobSide {
    Left,
    Right
}

export class MenuController {
    private menuVisible: MutableState<boolean> = mutableState<boolean>(false)
    private pressPosition: MutableState<Position> = mutableState<Position>(Position.Zero)

    constructor() { }

    get visible(): boolean {
        return this.menuVisible.value
    }

    set visible(value: boolean) {
        this.menuVisible.value = value
    }

    get position(): Position {
        return this.pressPosition.value
    }

    set position(value: Position) {
        this.pressPosition.value = value
    }

    movePosition(dx: float, dy: float): void {
        this.position = this.position.translate(dx, dy)
    }
}

export class KnobController {
    public readonly side: KnobSide
    public selectionRect: MutableState<Rect> = mutableState<Rect>(Rect.empty())
    public stripeBounds: MutableState<Rect> = mutableState<Rect>(Rect.empty())
    private _pressed: MutableState<boolean> = mutableState<boolean>(false)

    public pressOffset: MutableState<Position> = mutableState<Position>(Position.Zero)
    public dragPosition: MutableState<Position> = mutableState<Position>(Position.Zero)

    constructor(side: KnobSide) {
        this.side = side
    }

    checkAndSet(rect: Rect): void {
        if (!RectExt.equals(rect, this.selectionRect.value)) {
            this.selectionRect.value = rect
        }
    }

    get pressed(): boolean {
        return this._pressed.value
    }

    set pressed(value: boolean) {
        this._pressed.value = value
    }

    startDrag(pointerX: float, pointerY: float, knobGlobalX: float, knobGlobalY: float): void {
        this.pressed = true
        this.pressOffset.value = new Position(pointerX - knobGlobalX, pointerY - knobGlobalY)
        this.dragPosition.value = new Position(pointerX, pointerY)
    }

    onDrag(pointerX: float, pointerY: float): void {
        this.dragPosition.value = new Position(pointerX, pointerY)
    }

    reset(): void {
        this.dragPosition.value = Position.Zero
        this.pressOffset.value = Position.Zero
        this.pressed = false
    }
}

export class StripeNode extends ComponentNode {
    static WIDTH: number = 2

    private _selectionRect = Rect.empty()
    constructor() {
        super(ComponentType.StripeNode)
    }

    get selectionRect(): Rect {
        return this._selectionRect
    }

    set selectionRect(value: Rect) {
        this._selectionRect = value
    }
}

@memo
export function Stripe(selectionRect: Rect, style: Style): void {
    NodeAttach(() => new StripeNode(), (node : StripeNode) => {
        node.selectionRect = selectionRect
        UseStyle(style)
        UseStyle({ height: Math.ceil(selectionRect.bottom - selectionRect.top).toInt() })
    })
}

class KnobDrawer extends ComponentDrawer {
    paint: Paint = Paint.make()
    path: Path = Path.make()
    side: KnobSide | undefined
    pressed: boolean = false

    drawComponent(canvas: Canvas, node: ComponentNode): void {
        if (node.boxWidth != node.boxHeight) {
            throw new Error("Knob has to be quadratic.")
        }

        this.paint.isAntiAlias = true
        this.paint.mode = PaintMode.FILL
        this.paint.strokeWidth = 0
        this.paint.color = node.style.color.value

        if (this.path.empty) {
            this.rebuildPath((this.pressed ? node.boxWidth / 2 : node.boxWidth / 3).toFloat(), node)
        }

        canvas.drawPath(this.path, this.paint)
    }

    rebuildPath(r: float, node: ComponentNode): void {
        if (this.side == KnobSide.Left) {
            this.path
            .moveTo(node.boxWidth.toFloat(), 0.0f)
            .rLineTo(0.0f, r)
            .rEllipticalArcTo(r, r, 270, 1, 0, -r, -r)
            .closePath()
        } else if (this.side == KnobSide.Right) {
            this.path.moveTo(0, 0).rLineTo(r, 0).rEllipticalArcTo(r, r, 270, 1, 0, -r, r).closePath()
        }
    }
}

export class KnobNode extends ComponentNode {
    public stripeSize: Size = size(0, 0)
    public pressOffset: Position = Position.Zero
    public dragPosition: Position = Position.Zero
    public visibilityMargins: Indents = Indents.Zero

    public onDragScroll?: (dx: float, dy: float) => void
    private horizontalScroll: float = 0
    private verticalScroll: float = 0

    private _knobDrawer: KnobDrawer

    get drawer(): Drawer {
        return this._knobDrawer
    }

    constructor(side: KnobSide) {
        super(ComponentType.KnobNode)
        this._knobDrawer = new KnobDrawer()
        this._knobDrawer.side = side
    }

    get pressed(): boolean {
        return this._knobDrawer.pressed
    }
    set pressed(value: boolean) {
        if (this._knobDrawer.pressed != value) {
            this._knobDrawer.path.reset()
            this._knobDrawer.pressed = value
        }
    }

    applyDragScroll(dx: float, dy: float): void {
        if (dx != this.horizontalScroll || dy != this.verticalScroll) {
            this.horizontalScroll = dx
            this.verticalScroll = dy
            const callback = this.onDragScroll
            if (callback) {
                scheduleCallback(() => callback(dx, dy))
            }
        }
    }
}

export interface KnobOptions {
    visibilityMargins: Indents
    onDragScroll: (dx: float, dy: float) => void
}

export class KnobStyle extends Style implements KnobOptions {
    // @SuppressWarnings("late-initialization")
    visibilityMargins!: Indents
    // @SuppressWarnings("late-initialization")
    onDragScroll!: (dx: float, dy: float) => void
}

@memo
export function Knob(knobController: KnobController,
    textState: TextFieldState,
    menuController: MenuController,
    style: KnobStyle,
    textBoxOrigin: Position
): void {
    const bounds: MutableState<Rect> = rememberMutableState<Rect>(Rect.empty())

    OnPointerDown((event: PointerEvent) => {
        // @SuppressWarnings("mixed-numeric-comparison")
        if (!event.consumed && event.x >= bounds.value.left && event.x <= bounds.value.right && event.y >= bounds.value.top && event.y <= bounds.value.bottom) {
            knobController.startDrag(event.x.toFloat(), event.y.toFloat(), bounds.value.left, bounds.value.top)
            menuController.visible = false
            event.consume()
        } else {
            knobController.reset()
        }
    })

    OnPointerUp((event: PointerEvent) => {
        if (!event.consumed && knobController.pressed) {
            knobController.reset()
            menuController.visible = !textState.selection.isEmpty()

            const rect = knobController.selectionRect.value
            menuController.position = new Position(textBoxOrigin.x + (knobController.side == KnobSide.Left ? rect.left : rect.right), textBoxOrigin.y + rect.top)

            event.consume()
        }
    })

    OnPointerDrag((event: PointerEvent) => {
        if (!event.consumed && knobController.pressed) {
            knobController.onDrag(event.x.toFloat(), event.y.toFloat())
            event.consume()
        }
    })

    NodeAttach(() => { return new KnobNode(knobController.side) }, (node: KnobNode) => {
        node.pressOffset = knobController.pressOffset.value
        node.dragPosition = knobController.dragPosition.value
        node.pressed = knobController.pressed
        node.visibilityMargins = style.visibilityMargins
        node.onDragScroll = style.onDragScroll

        UseStyle(style)
        OnBoundsChange((event: ComponentBoundsChangedEvent) => {
            bounds.value = Rect.create(event.globalX.toFloat(), event.globalY.toFloat(), (event.globalX + event.width).toFloat(), (event.globalY + event.height).toFloat())
        })
    })
}

@memo
export function ComputeMenuPosition(pressPosition: Position, popupSize: Size, windowWidth: number): Position {
    if (popupSize.equals(Size.Zero)) {
        return pressPosition
    }

    let x = Math.max(1, pressPosition.x - popupSize.width / 2).toFloat()
    let y = Math.max(1, pressPosition.y - MENU_BOTTOM_GAP.toFloat() - popupSize.height).toFloat()

    let rightBound = x + popupSize.width + 1
    if (rightBound > windowWidth) {
        let delta = rightBound - windowWidth
        x = (x - delta).toFloat()
    }

    return new Position(x, y)
}
