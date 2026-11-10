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

import { pointer } from '@koalaui/interop'
import { CanvasBase } from "./generated/CanvasBase"
import { ClipMode } from './generated/ClipMode'
import { Path } from './generated/Path'
import { Region } from './generated/Region'
import { Rect, RRect } from './generated/Rect'
import { Paint } from './generated/Paint'

export class Canvas extends CanvasBase {
    constructor(ptr: pointer, managed: boolean) {
        super(ptr, managed)
    }
    private _xscale: float = 1f
    private _yscale: float = 1f

    set xscale(value: float) {
        this._xscale = value
    }
    get xscale(): float {
        return this._xscale
    }
    set yscale(value: float) {
        this._yscale = value
    }
    get yscale(): float {
        return this._yscale
    }

    // Assign, not compose. SkCanvas::scale concatenates onto the matrix, but this
    // field tracks the scale of the scope a caller is in, and scale() is called
    // in places that are not wrapped in a matching save/restore — composing would
    // accumulate across those and leave the value wrong from then on, where
    // assigning self-corrects on the next balanced call. save/restore below is
    // what makes the nested case right.
    override scale(x: float, y: float): void {
        this._xscale = x
        this._yscale = y
        super.scale(x, y)
    }

    // The scale a canvas is under has to survive save/restore like every other
    // piece of its state, because callers read it back out MID-DRAW: the shadow
    // operator takes the density from it, and Recorder.begin seeds a nested
    // recording with it. A plain field does not come back on restore, so a scale
    // set inside a nested draw (a diagram fitting itself to its box) stayed
    // visible after the matching restore — and the next mid-draw reader got that
    // fit scale instead of the real density. Windowed the stale value is ~1 and
    // nothing shows; scaled (fullscreen, zoom) it is wrong by the fit.
    private scaleStack: float[] = []
    private yscaleStack: float[] = []
    private saveCountStack: int[] = []

    // Every save LEVEL must be tracked, not just save(): saveLayer/saveLayerRect
    // open one too, so a stack that mirrored only save() would pop a scale the
    // matching restore does not own, and drift further out of step with each
    // layer.
    override save(): int {
        const count = super.save()
        this.pushScale(count)
        return count
    }

    override saveLayer(paint: Paint): int {
        const count = super.saveLayer(paint)
        this.pushScale(count)
        return count
    }

    override saveLayerRect(bounds: Rect, paint: Paint, flag: int): int {
        const count = super.saveLayerRect(bounds, paint, flag)
        this.pushScale(count)
        return count
    }

    private pushScale(count: int): void {
        // A failed native save returns 0. Recording it would put an entry below
        // every legitimate saveCount, and the `>=` scan in restoreToCount would
        // halt on it — leaving the levels above it unwound for the canvas's life.
        if (count <= 0) return
        this.scaleStack.push(this._xscale)
        this.yscaleStack.push(this._yscale)
        this.saveCountStack.push(count)
    }

    override restore(): void {
        this.popScaleTo(this.saveCountStack.length - 1)
        super.restore()
    }

    override restoreToCount(saveCount: int): void {
        // `>=`, not `>`: save() returns the count from BEFORE the save (the repo's
        // Canvas.test pins this), so the level being unwound is the one recorded
        // with exactly `saveCount`. With `>` that entry is never popped — and
        // since the framework unwinds per-node saves with
        // restoreToCount(savedState), the stack desyncs after the first node and
        // the scale stops reverting: a window that switches to fullscreen keeps
        // reporting its old scale.
        let keep = this.saveCountStack.length
        while (keep > 0 && this.saveCountStack[keep - 1] >= saveCount) keep--
        this.popScaleTo(keep)
        super.restoreToCount(saveCount)
    }

    private popScaleTo(depth: int): void {
        // An unmatched restore is a no-op on the native canvas and has to stay
        // one here: with an empty stack `depth` is -1, the guard `length > depth`
        // is never satisfied (pop() on an empty array returns undefined and
        // leaves the length alone), and the loop would spin forever on the draw
        // thread.
        if (depth < 0) return
        while (this.saveCountStack.length > depth) {
            this.saveCountStack.pop()
            this._xscale = this.scaleStack.pop()!
            this._yscale = this.yscaleStack.pop()!
        }
    }

    clipRect(left: float, top: float, right: float, bottom: float, mode: ClipMode, antiAlias: boolean): void {
        super.clipRect(left, top, right, bottom, mode, antiAlias, false)
    }
    clipRRect(rrect: RRect, mode: ClipMode, antiAlias: boolean): void {
        super.clipRRect(rrect, mode, antiAlias, false)
    }
    clipPath(path: Path, mode: ClipMode, antiAlias: boolean): void {
        super.clipPath(path, mode, antiAlias, false)
    }
    clipRegion(region: Region, mode: ClipMode): void {
        super.clipRegion(region, mode, false)
    }
}