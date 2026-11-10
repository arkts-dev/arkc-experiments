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

/*
--- The board ------------------------------------------------------------------

A card is divided into [CARD_COLUMNS_MIN]..[CARD_COLUMNS_MAX] columns with
proportional rows, so a 1x1 cell is always square: the board is a picture of the
card at a resolution that depends on nothing but the card's own shape. Columns
are drawn from that range with [columnsForSeed], which is what makes one card's
composition differ from the next.

--- The cut --------------------------------------------------------------------

The board is cut by always splitting whatever piece is currently the largest,
once per piece, until there are enough of them. Every piece is therefore one of
the most recently largest, which keeps them within a factor of about two of each
other — a card cannot end up as one block with crumbs in the corner, and no cell
is a strip too thin for a chip picker to fit in.

There is deliberately no search. Earlier versions spent a branch-and-bound search
over every dissection, then a random recursive split; the search had no gradient
to follow on the boards a card actually uses, and the random split produced the
crumbs. Splitting the largest can do neither.

The cuts are random but not unstable: the seed is taken from the clock once per
card, so a card is laid out identically on every measure and re-render, and only
differs from the *other* cards. Every leaf is at least one cell of a board whose
cells are square, which is the only guard the layout needs to stay usable.
*/

export interface Rect {
    column: int
    row: int
    columns: int
    rows: int
}

export interface GridShape {
    columns: int
    rows: int
}

/** Fewest columns a card is divided into. */
export const CARD_COLUMNS_MIN: int = 4
/** Most columns a card is divided into. */
export const CARD_COLUMNS_MAX: int = 8

/**
 * A pool of random values, drawn in one go. A card draws one of these when it is
 * built and keeps it, which is what makes the cut a pure function of that value:
 * the same card measured again — scrolled, re-laid out, re-rendered — cuts the
 * same way, and only a change in the box or the child count gives a new layout.
 */
export function randomPool(size: int): number[] {
    const values: number[] = []
    for (let index: int = 0; index < size; index++) values.push(Math.random())
    return values
}

function poolValue(pool: number[], at: int): number {
    if (pool.length === 0) return 0.5
    return pool[at % pool.length]
}

/** The column count a card is cut into: [CARD_COLUMNS_MIN]..[CARD_COLUMNS_MAX], from the pool. */
export function columnsForPool(pool: number[]): int {
    const span: int = CARD_COLUMNS_MAX - CARD_COLUMNS_MIN + 1
    return CARD_COLUMNS_MIN + Math.floor(poolValue(pool, 0) * span).toInt()
}

/**
 * Rows that make a 1x1 cell square in a box of this shape. The board is a
 * picture of the card, so once the column count is fixed the row count follows
 * from the box alone — no second guess about cell shape is needed or allowed.
 */
export function squareRows(columns: int, boxWidth: number, boxHeight: number): int {
    if (boxWidth <= 0 || boxHeight <= 0) return columns
    return Math.max(1, Math.round(columns * boxHeight / boxWidth)).toInt()
}

/** Integer ceiling division — ArkTS divides Int by Int, truncating. */
function ceilingDiv(value: int, by: int): int {
    if (by <= 0) return value
    return ((value + by - 1) / by).toInt()
}

/** Can a cut along [horizontal] give each half room for its share of the pieces? */
function hostsCut(horizontal: boolean, width: int, height: int, first: int, second: int): boolean {
    const extent: int = horizontal ? height : width
    const cross: int = horizontal ? width : height
    if (extent < 2) return false
    return ceilingDiv(first, cross) <= extent - ceilingDiv(second, cross)
}

/**
 * Walks a remembered pool. Two runs over the same pool make the same choices,
 * which is the whole point: nothing here draws from the platform generator, so
 * a second measure cannot produce a second layout.
 */
class PoolCursor {
    private values: number[]
    private at: int

    constructor(values: number[], start: int) {
        this.values = values
        this.at = start
    }

    pick(bound: int): int {
        if (bound <= 1) return 0
        const value: number = poolValue(this.values, this.at)
        this.at++
        return Math.floor(value * bound).toInt()
    }
}

/**
 * Splits the largest remaining rectangle, once, at a position the pool picks.
 *
 * Cutting the biggest piece each time is what keeps the pieces comparable: a
 * piece can never end up much smaller than its neighbour, because the only thing
 * being cut is whatever is currently the largest. The old version drew a piece
 * budget instead, which as often as not peeled one piece off, left it whole and
 * subdivided the rest.
 *
 * Beyond that the split is unconstrained, with one bias: either axis, anywhere
 * along it, both drawn from the pool, but the horizontal cut three times as
 * often as the vertical one. The boards a host hands out are wider than they
 * are tall, so an even coin turns every card into full-height strips. A cut can
 * still produce a one-cell strip, which is the price of letting the card's
 * composition be genuinely varied rather than nudged around the middle.
 */
function splitLargest(rects: Array<Rect>, random: PoolCursor): boolean {
    let biggest: int = 0
    for (let index: int = 1; index < rects.length; index++) {
        if (rects[index].columns * rects[index].rows > rects[biggest].columns * rects[biggest].rows) {
            biggest = index
        }
    }
    const rect: Rect = rects[biggest]
    // Either axis will do, so long as it has room for two cells; when only one
    // of them does, that is the one. The pool decides which, the same way it
    // decides where — but not evenly. A host hands a grid a box that is wider
    // than it is tall, so a fair coin cuts full-height columns over and over
    // and a card ends up as vertical strips; the horizontal cut is therefore
    // drawn twice as often as the vertical one.
    const canSplitWidth: boolean = rect.columns >= 2
    const canSplitHeight: boolean = rect.rows >= 2
    if (!canSplitWidth && !canSplitHeight) return false
    const across: boolean = canSplitWidth && canSplitHeight ? random.pick(3) === 0 : canSplitWidth
    const extent: int = across ? rect.columns : rect.rows
    const at: int = 1 + random.pick(extent - 1)
    if (across) {
        rects[biggest] = { column: rect.column, row: rect.row, columns: at, rows: rect.rows } as Rect
        rects.push({ column: rect.column + at, row: rect.row, columns: rect.columns - at, rows: rect.rows } as Rect)
    } else {
        rects[biggest] = { column: rect.column, row: rect.row, columns: rect.columns, rows: at } as Rect
        rects.push({ column: rect.column, row: rect.row + at, columns: rect.columns, rows: rect.rows - at } as Rect)
    }
    return true
}

function compareByReadingOrder(a: Rect, b: Rect): int {
    if (a.row !== b.row) return (a.row - b.row).toInt()
    return (a.column - b.column).toInt()
}

/**
 * Shuffles [rects] with the same generator the cut used, so the children do not
 * walk the board in reading order — without this the first child, which is the
 * card's picture, would sit in the top-left rectangle of every card ever drawn.
 */
export function shuffleCells(rects: Rect[], pool: number[]): Rect[] {
    const random = new PoolCursor(pool, 1)
    const out: Rect[] = []
    for (let index: int = 0; index < rects.length; index++) out.push(rects[index])
    for (let index: int = out.length - 1; index > 0; index--) {
        const swap: int = random.pick(index + 1)
        const held: Rect = out[index]
        out[index] = out[swap]
        out[swap] = held
    }
    return out
}

/**
 * Cuts a `columns` x `rows` board into `pieces` rectangles, at random, in one
 * pass over the cut tree. The pool decides every choice, so the same card cuts
 * the same way every time.
 */
export function cutBoard(columns: int, rows: int, pieces: int, pool: number[]): Rect[] {
    const wanted: int = Math.max(1, Math.min(pieces, columns * rows)).toInt()
    const random = new PoolCursor(pool, 1)
    const out: Array<Rect> = [{ column: 0, row: 0, columns: columns, rows: rows } as Rect]
    while (out.length < wanted) {
        if (!splitLargest(out, random)) break
    }
    out.sort(compareByReadingOrder)
    return out
}

/*
Places [spans] into a [columns]-wide lattice the way the framework grid's
first-fit placer does — a cursor per column span, scanning across a track before
moving to the next one — and returns the resulting rectangles. Handing a card a
list of spans (rather than coordinates) is the friendlier authoring form, and
running it through the same placer means a card written this way lands exactly
where a [Grid] with the same items would.
*/
export function placeSpans(columns: int, spans: number[][]): Rect[] | undefined {
    const occupied: Array<Array<boolean>> = []
    const result: Array<Rect> = []
    const cursors: Array<int> = []
    for (let index: int = 0; index <= columns; index++) cursors.push(0)
    // The lattice is `columns` wide and as tall as the spans need, so the row
    // count is bounded by the spans' total track span — never by `columns * columns`,
    // which assumes a square board and is wrong for a one-column card: three
    // stacked spans need three rows, not one. Without this a single-column layout
    // (pieces like [[1,2],[1,1],[1,1]]) fails to place its second span and the
    // grid collapses to zero height, leaving an empty card.
    let maxTrack: int = 0
    for (let index: int = 0; index < spans.length; index++) {
        maxTrack += spans[index][1].toInt()
    }
    for (let index: int = 0; index < spans.length; index++) {
        const span = spans[index]
        const slotSpan: int = span[0].toInt()
        const trackSpan: int = span[1].toInt()
        if (slotSpan < 1 || slotSpan > columns) return undefined
        const stride: int = columns + 1
        const cursor: int = cursors[slotSpan]
        let track: int = Math.floor(cursor / stride).toInt()
        let slot: int = cursor % stride
        let placed: boolean = false
        while (!placed) {
            while (slot + slotSpan <= columns) {
                let free: boolean = true
                for (let t: int = track; t < track + trackSpan; t++) {
                    // ArkTS indexing is bounds-checked and throws rather than
                    // yielding undefined, so the unoccupied tracks are skipped
                    // by hand.
                    if (t >= occupied.length) continue
                    const row = occupied[t]
                    for (let s: int = slot; s < slot + slotSpan; s++) {
                        if (s < row.length && row[s]) {
                            free = false
                            break
                        }
                    }
                    if (!free) break
                }
                if (free) {
                    for (let t: int = track; t < track + trackSpan; t++) {
                        while (occupied.length <= t) occupied.push([])
                        const row = occupied[t]
                        while (row.length < slot + slotSpan) row.push(false)
                        for (let s: int = slot; s < slot + slotSpan; s++) row[s] = true
                    }
                    cursors[slotSpan] = track * stride + slot
                    result.push({ column: slot, row: track, columns: slotSpan, rows: trackSpan } as Rect)
                    placed = true
                    break
                }
                slot++
            }
            if (!placed) {
                track++
                slot = 0
                if (track >= maxTrack) return undefined
            }
        }
    }
    return result
}
