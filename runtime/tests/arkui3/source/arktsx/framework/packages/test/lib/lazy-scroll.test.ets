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

import { Assert } from "@koalaui/harness"
import { IntegerRange, IntegerRangeBound, boundByDirection, oppositeBound } from "../../../lib/layout/IntegerRange"
import { IntegerRangeWithSpan } from "../../../lib/layout/IntegerRangeWithSpan"
import { Span } from "../../../lib/layout/span"
import { Direction } from "../../../lib/layout/direction"
import {
    ItemsRangesImpl,
    ItemsRangesComposite,
    ItemsRangesModel
} from "../../../lib/layout/ItemsRanges"
import { NavigationPosition, NavigationRequest } from "../../../lib/layout/lazyNavigation"
import { CapacityUnits } from "../../../lib/layout/LazyOptions"
import { Orientation } from "../../../lib/layout/policy"
import { Size, size as createSize } from "../../../lib/layout/size"

export async function testLazyScroll(): Promise<void> {
    testIntegerRange()
    testIntegerRangeWithSpan()
    testItemsRanges()
    testItemsRangesComposite()
    testItemsRangesModel()
    testBoundHelpers()
    testCapacityUnits()
    testNavigationRequest()
    testSpanOperations()
    testSizeOperations()
    testOrientationEnum()
    console.log("[TEST] Lazy scroll tests completed successfully")
}

function testIntegerRange(): void {
    // empty range
    const empty = IntegerRange.empty()
    Assert.isTrue(empty.isEmpty(), "empty range should be empty")
    Assert.equal(empty.size, 0, "empty range size should be 0")
    Assert.equal(empty.first, 0, "empty range first should be 0")
    Assert.equal(empty.last, -1, "empty range last should be -1")

    // createWithSize
    const range = IntegerRange.createWithSize(5, 10)
    Assert.isFalse(range.isEmpty(), "range should not be empty")
    Assert.equal(range.first, 5, "range first should be 5")
    Assert.equal(range.last, 14, "range last should be 14")
    Assert.equal(range.size, 10, "range size should be 10")

    // createWithRange
    const range2 = IntegerRange.createWithRange(0, 4)
    Assert.equal(range2.first, 0, "range2 first should be 0")
    Assert.equal(range2.last, 4, "range2 last should be 4")
    Assert.equal(range2.size, 5, "range2 size should be 5")

    // contains
    Assert.isTrue(range2.contains(0), "range2 should contain 0")
    Assert.isTrue(range2.contains(4), "range2 should contain 4")
    Assert.isFalse(range2.contains(5), "range2 should not contain 5")
    Assert.isFalse(range2.contains(-1), "range2 should not contain -1")

    // intersection
    const a = IntegerRange.createWithRange(0, 5)
    const b = IntegerRange.createWithRange(3, 8)
    const inter = a.intersection(b)
    Assert.equal(inter.first, 3, "intersection first should be 3")
    Assert.equal(inter.last, 5, "intersection last should be 5")
    Assert.equal(inter.size, 3, "intersection size should be 3")

    // no intersection
    const c = IntegerRange.createWithRange(0, 2)
    const d = IntegerRange.createWithRange(5, 8)
    const noInter = c.intersection(d)
    Assert.isTrue(noInter.isEmpty(), "non-overlapping ranges should have empty intersection")

    // hasIntersection
    Assert.isTrue(a.hasIntersection(b), "overlapping ranges should have intersection")
    Assert.isFalse(c.hasIntersection(d), "non-overlapping ranges should not have intersection")

    // translate
    const t = IntegerRange.createWithRange(10, 20)
    t.translate(5)
    Assert.equal(t.first, 15, "after translate +5, first should be 15")
    Assert.equal(t.last, 25, "after translate +5, last should be 25")

    // move
    const m = IntegerRange.createWithRange(0, 4)
    m.move(10)
    Assert.equal(m.first, 10, "after move to 10, first should be 10")
    Assert.equal(m.size, 5, "size should be preserved after move")

    // closest
    const cl = IntegerRange.createWithRange(5, 10)
    Assert.equal(cl.closest(7, -1), 7, "closest of contained value should be the value itself")
    Assert.equal(cl.closest(3, -1), 5, "closest of value below range should be first")
    Assert.equal(cl.closest(12, -1), 10, "closest of value above range should be last")
    Assert.equal(IntegerRange.empty().closest(5, -1), -1, "closest in empty range should be default")

    // attach
    const at1 = IntegerRange.createWithRange(0, 4)
    const at2 = IntegerRange.createWithRange(5, 9)
    at1.attach(at2)
    Assert.equal(at1.first, 0, "after attaching forward, first stays 0")
    Assert.equal(at1.size, 10, "after attaching forward, size should be 10")

    // clip
    const clipRange = IntegerRange.createWithRange(0, 20)
    const clipBy = IntegerRange.createWithRange(5, 15)
    clipRange.clip(clipBy)
    Assert.equal(clipRange.first, 5, "after clip, first should be 5")
    Assert.equal(clipRange.last, 15, "after clip, last should be 15")

    // equals
    const e1 = IntegerRange.createWithRange(0, 4)
    const e2 = IntegerRange.createWithRange(0, 4)
    const e3 = IntegerRange.createWithRange(0, 5)
    Assert.isTrue(e1.equals(e2), "identical ranges should be equal")
    Assert.isFalse(e1.equals(e3), "different ranges should not be equal")
    Assert.isTrue(IntegerRange.empty().equals(IntegerRange.empty()), "empty ranges should be equal")

    // iterate
    const iterRange = IntegerRange.createWithRange(0, 4)
    let sum: long = 0
    iterRange.iterate((i: long) => { sum += i })
    Assert.equal(sum, 10, "sum of 0..4 should be 10")

    // bound
    Assert.equal(range2.bound(IntegerRangeBound.First), 0, "first bound should be first element")
    Assert.equal(range2.bound(IntegerRangeBound.Last), 4, "last bound should be last element")

    // size setter
    const sizeRange = IntegerRange.createWithSize(0, 5)
    sizeRange.size = 10
    Assert.equal(sizeRange.size, 10, "after setting size to 10, size should be 10")
    Assert.equal(sizeRange.last, 9, "last should be first + size - 1")

    // set (copy from another range)
    const setSrc = IntegerRange.createWithRange(3, 7)
    const setDst = IntegerRange.createWithRange(0, 0)
    setDst.set(setSrc)
    Assert.isTrue(setDst.equals(setSrc), "after set, should equal source")

    console.log("[TEST] IntegerRange tests passed")
}

function testIntegerRangeWithSpan(): void {
    // empty
    const empty = IntegerRangeWithSpan.empty()
    Assert.isTrue(empty.range.isEmpty(), "empty range with span should have empty range")

    // create
    const range = IntegerRange.createWithRange(0, 4)
    const span = Span.createWithLength(0, 100)
    const rws = IntegerRangeWithSpan.create(range, span)
    Assert.equal(rws.range.first, 0, "range first should be 0")
    Assert.equal(rws.span.length, 100, "span length should be 100")

    // copy
    const copy = rws.copy()
    Assert.isTrue(copy.range.equals(rws.range), "copy range should equal original")
    Assert.isTrue(copy.span.equals(rws.span), "copy span should equal original")

    // set
    const other = IntegerRangeWithSpan.create(
        IntegerRange.createWithRange(5, 9),
        Span.createWithLength(10, 50)
    )
    rws.set(other)
    Assert.equal(rws.range.first, 5, "after set, first should be 5")
    Assert.equal(rws.span.from, 10, "after set, span from should be 10")

    // join
    const j1 = IntegerRangeWithSpan.create(
        IntegerRange.createWithRange(0, 2),
        Span.createWithLength(0, 50)
    )
    const j2 = IntegerRangeWithSpan.create(
        IntegerRange.createWithRange(3, 5),
        Span.createWithLength(60, 100)
    )
    j1.join(j2)
    Assert.equal(j1.range.last, 5, "after join, last should be 5")
    Assert.equal(j1.span.from, 0, "after join, span from should be min")
    Assert.equal(j1.span.to, 160, "after join, span to should be max")

    // pendingComputeBound
    const pcb = new IntegerRangeWithSpan(
        IntegerRange.createWithRange(0, 4),
        Span.createWithLength(0, 100),
        IntegerRangeBound.First
    )
    Assert.equal(pcb.pendingComputeBound, IntegerRangeBound.First, "pendingComputeBound should be First")

    console.log("[TEST] IntegerRangeWithSpan tests passed")
}

function testItemsRanges(): void {
    // empty
    const empty = ItemsRangesImpl.empty()
    Assert.isTrue(empty.visibleRange.isEmpty(), "empty visible range")
    Assert.isTrue(empty.activeRange.isEmpty(), "empty active range")
    Assert.isTrue(empty.entireRange.isEmpty(), "empty entire range")

    // copy
    const ranges = new ItemsRangesImpl(
        IntegerRange.createWithRange(0, 2),
        IntegerRange.createWithRange(0, 5),
        IntegerRange.createWithRange(0, 10)
    )
    const copy = ranges.copy()
    Assert.isTrue(copy.visibleRange.equals(ranges.visibleRange), "copy visible should match")
    Assert.isTrue(copy.activeRange.equals(ranges.activeRange), "copy active should match")
    Assert.isTrue(copy.entireRange.equals(ranges.entireRange), "copy entire should match")

    // verify containment: visible < active < entire
    Assert.isTrue(ranges.entireRange.contains(ranges.activeRange.first), "entire contains active first")
    Assert.isTrue(ranges.entireRange.contains(ranges.activeRange.last), "entire contains active last")
    Assert.isTrue(ranges.activeRange.contains(ranges.visibleRange.first), "active contains visible first")
    Assert.isTrue(ranges.activeRange.contains(ranges.visibleRange.last), "active contains visible last")

    console.log("[TEST] ItemsRanges tests passed")
}

function testItemsRangesComposite(): void {
    // empty
    const empty = ItemsRangesComposite.empty()
    Assert.isTrue(empty.isEmpty(), "empty composite should be empty")

    // create with active clipped to entire
    const entire = IntegerRange.createWithRange(0, 19)
    const active = IntegerRange.createWithRange(5, 14)
    const composite = ItemsRangesComposite.create(entire, active)
    Assert.equal(composite.entireRange.size, 20, "entire range size should be 20")
    Assert.equal(composite.activeRange.first, 5, "active first should be 5")
    Assert.equal(composite.activeRange.last, 14, "active last should be 14")

    // clip active when exceeding entire
    const overActive = IntegerRange.createWithRange(15, 25)
    const clipped = ItemsRangesComposite.create(entire, overActive)
    Assert.equal(clipped.activeRange.last, 19, "active should be clipped to entire.last")

    // expand forward
    const expand = ItemsRangesComposite.create(
        IntegerRange.createWithRange(0, 19),
        IntegerRange.createWithRange(0, 4)
    )
    expand.expandActiveRange(10, Direction.Forward)
    Assert.equal(expand.activeRange.size, 10, "after expand forward, active size should be 10")
    Assert.equal(expand.activeRange.first, 0, "expand forward keeps first unchanged")

    // expand backward
    const expandBack = ItemsRangesComposite.create(
        IntegerRange.createWithRange(0, 19),
        IntegerRange.createWithRange(15, 19)
    )
    expandBack.expandActiveRange(5, Direction.Backward)
    Assert.equal(expandBack.activeRange.size, 5, "after expand backward, active size should be 5")
    Assert.equal(expandBack.activeRange.last, 19, "expand backward keeps last unchanged")

    // translate
    const tr = ItemsRangesComposite.create(
        IntegerRange.createWithRange(10, 29),
        IntegerRange.createWithRange(15, 24)
    )
    tr.translate(-5)
    Assert.equal(tr.entireRange.first, 5, "after translate, entire first should be 5")
    Assert.equal(tr.activeRange.first, 10, "after translate, active first should be 10")

    // moveActiveRange
    const move = ItemsRangesComposite.create(
        IntegerRange.createWithRange(0, 19),
        IntegerRange.createWithRange(0, 4)
    )
    move.moveActiveRange(5)
    Assert.equal(move.activeRange.first, 5, "after moveActiveRange, first should be 5")

    // size setter
    const sizeComposite = ItemsRangesComposite.create(
        IntegerRange.createWithRange(0, 9),
        IntegerRange.createWithRange(0, 9)
    )
    sizeComposite.size = 5
    Assert.equal(sizeComposite.entireRange.size, 5, "after size setter, entire size should be 5")

    // copy
    const orig = ItemsRangesComposite.create(
        IntegerRange.createWithRange(0, 9),
        IntegerRange.createWithRange(0, 4)
    )
    const compCopy = orig.copy()
    Assert.isTrue(compCopy.entireRange.equals(orig.entireRange), "copy entire should match")
    Assert.isTrue(compCopy.activeRange.equals(orig.activeRange), "copy active should match")

    // translateActiveRange
    const tar = ItemsRangesComposite.create(
        IntegerRange.createWithRange(0, 19),
        IntegerRange.createWithRange(5, 9)
    )
    tar.translateActiveRange(3)
    Assert.equal(tar.activeRange.first, 8, "after translateActiveRange +3, first should be 8")
    Assert.equal(tar.activeRange.last, 12, "after translateActiveRange +3, last should be 12")

    // expand beyond entire clips
    const expandClip = ItemsRangesComposite.create(
        IntegerRange.createWithRange(0, 9),
        IntegerRange.createWithRange(0, 4)
    )
    expandClip.expandActiveRange(20, Direction.Forward)
    Assert.isTrue(expandClip.activeRange.last <= 9, "active should be clipped to entire range")
    Assert.equal(expandClip.activeRange.size, 10, "active size should be entire range size after max expand")

    console.log("[TEST] ItemsRangesComposite tests passed")
}

function testItemsRangesModel(): void {
    // empty
    const empty = ItemsRangesModel.empty()
    Assert.isTrue(empty.entireRange.isEmpty(), "empty model entire range")
    Assert.isTrue(empty.activeRange.isEmpty(), "empty model active range")
    Assert.isTrue(empty.visibleRange.isEmpty(), "empty model visible range")

    // flush with no changes returns 0
    const model = ItemsRangesModel.empty()
    const flags = model.flush()
    Assert.equal(flags, 0, "flush with no changes should return 0 flags")

    // set ranges and verify getters
    model.rangesComposite.entireRange = IntegerRange.createWithRange(0, 19)
    model.rangesComposite.activeRange = IntegerRange.createWithRange(0, 9)
    model.visibleRangeWithSpan.range = IntegerRange.createWithRange(0, 4)
    Assert.equal(model.entireRange.size, 20, "model entire size should be 20")
    Assert.equal(model.activeRange.size, 10, "model active size should be 10")
    Assert.equal(model.visibleRange.size, 5, "model visible size should be 5")

    // flush detects changes
    const changedFlags = model.flush()
    Assert.isTrue(changedFlags != 0, "flush should detect range changes")

    // second flush with no changes
    const noChange = model.flush()
    Assert.equal(noChange, 0, "second flush with no changes should return 0")

    // visibleRangeAtBound
    Assert.isTrue(model.visibleRangeAtBound(IntegerRangeBound.First), "visible at first bound of active")
    Assert.isFalse(model.visibleRangeAtBound(IntegerRangeBound.Last), "visible not at last bound of active")

    // activeRangeAtBound
    Assert.isTrue(model.activeRangeAtBound(IntegerRangeBound.First), "active at first bound of entire")
    Assert.isFalse(model.activeRangeAtBound(IntegerRangeBound.Last), "active not at last bound of entire")

    // asItemsRanges
    const itemsRanges = model.asItemsRanges()
    Assert.isTrue(itemsRanges.entireRange.equals(model.entireRange), "asItemsRanges entire should match")
    Assert.isTrue(itemsRanges.activeRange.equals(model.activeRange), "asItemsRanges active should match")
    Assert.isTrue(itemsRanges.visibleRange.equals(model.visibleRange), "asItemsRanges visible should match")

    // snapshot
    const snapshot = model.snapshot
    Assert.isTrue(snapshot.entireRange.equals(model.entireRange), "snapshot entire should match")
    Assert.isTrue(snapshot.activeRange.equals(model.activeRange), "snapshot active should match")

    // maybeCreateEvent returns undefined when flags=0
    const noEvent = model.maybeCreateEvent(0)
    Assert.isTrue(noEvent === undefined, "maybeCreateEvent(0) should return undefined")

    // maybeCreateEvent returns event when flags != 0
    const event = model.maybeCreateEvent(1)
    Assert.isTrue(event !== undefined, "maybeCreateEvent(1) should return event")

    console.log("[TEST] ItemsRangesModel tests passed")
}

function testBoundHelpers(): void {
    // boundByDirection
    Assert.equal(boundByDirection(Direction.Forward), IntegerRangeBound.Last, "Forward -> Last bound")
    Assert.equal(boundByDirection(Direction.Backward), IntegerRangeBound.First, "Backward -> First bound")

    // oppositeBound
    Assert.equal(oppositeBound(IntegerRangeBound.First), IntegerRangeBound.Last, "opposite of First is Last")
    Assert.equal(oppositeBound(IntegerRangeBound.Last), IntegerRangeBound.First, "opposite of Last is First")

    // NavigationPosition values
    Assert.equal(NavigationPosition.First.valueOf(), 0, "First position should be 0")
    Assert.equal(NavigationPosition.Last.valueOf(), 1, "Last position should be 1")

    console.log("[TEST] Bound helper tests passed")
}

function testCapacityUnits(): void {
    // CapacityUnits enum values
    Assert.equal(CapacityUnits.Items.valueOf(), 0, "Items should be 0")
    Assert.equal(CapacityUnits.Pages.valueOf(), 1, "Pages should be 1")

    console.log("[TEST] CapacityUnits tests passed")
}

function testNavigationRequest(): void {
    // default constructor
    const req1 = new NavigationRequest()
    Assert.equal(req1.index, 0, "default index should be 0")
    Assert.equal(req1.position, NavigationPosition.First, "default position should be First")
    Assert.equal(req1.offset, 0, "default offset should be 0")
    Assert.isTrue(req1.navigateIfVisible, "default navigateIfVisible should be true")

    // custom constructor
    const req2 = new NavigationRequest(5, NavigationPosition.Last, 10, false)
    Assert.equal(req2.index, 5, "index should be 5")
    Assert.equal(req2.position, NavigationPosition.Last, "position should be Last")
    Assert.equal(req2.offset, 10, "offset should be 10")
    Assert.isFalse(req2.navigateIfVisible, "navigateIfVisible should be false")

    // index setter
    const req3 = new NavigationRequest()
    req3.index = 42
    Assert.equal(req3.index, 42, "after setting index to 42, index should be 42")

    // position setter
    req3.position = NavigationPosition.Last
    Assert.equal(req3.position, NavigationPosition.Last, "after setting position to Last")

    // offset setter
    req3.offset = 25
    Assert.equal(req3.offset, 25, "after setting offset to 25")

    // toString
    const str = req3.toString()
    Assert.isTrue(str.length > 0, "toString should produce non-empty string")
    Assert.isTrue(str.indexOf("42") >= 0, "toString should contain the index")

    console.log("[TEST] NavigationRequest tests passed")
}

function testSpanOperations(): void {
    // empty
    const empty = Span.empty()
    Assert.equal(empty.length, 0, "empty span length should be 0")
    Assert.equal(empty.from, 0, "empty span from should be 0")
    Assert.equal(empty.to, 0, "empty span to should be 0")

    // createWithLength
    const span = Span.createWithLength(10, 50)
    Assert.equal(span.from, 10, "span from should be 10")
    Assert.equal(span.length, 50, "span length should be 50")
    Assert.equal(span.to, 60, "span to should be 60")

    // createWithSpan
    const span2 = Span.createWithSpan(5, 25)
    Assert.equal(span2.from, 5, "span2 from should be 5")
    Assert.equal(span2.to, 25, "span2 to should be 25")
    Assert.equal(span2.length, 20, "span2 length should be 20")

    // copy
    const copy = span.copy()
    Assert.isTrue(copy.equals(span), "copy should equal original")

    // set
    const s = Span.createWithLength(0, 10)
    s.set(Span.createWithLength(20, 30))
    Assert.equal(s.from, 20, "after set, from should be 20")
    Assert.equal(s.length, 30, "after set, length should be 30")

    // join
    const j1 = Span.createWithLength(0, 50)
    const j2 = Span.createWithLength(60, 40)
    j1.join(j2)
    Assert.equal(j1.from, 0, "after join, from should be min")
    Assert.equal(j1.to, 100, "after join, to should be max")

    // hasIntersection
    const a = Span.createWithLength(0, 50)
    const b = Span.createWithLength(30, 50)
    const c = Span.createWithLength(60, 20)
    Assert.isTrue(a.hasIntersection(b), "overlapping spans should intersect")
    Assert.isFalse(a.hasIntersection(c), "non-overlapping spans should not intersect")

    // intersect
    const d = Span.createWithLength(10, 50) // [10, 60]
    const e = Span.createWithLength(30, 50) // [30, 80]
    d.intersect(e)
    Assert.equal(d.from, 30, "after intersect, from should be 30")
    Assert.equal(d.to, 60, "after intersect, to should be 60")

    // shift
    const shifted = Span.createWithLength(10, 50)
    // Span doesn't have translate, verify immutability
    const shiftedCopy = Span.createWithLength(shifted.from + 20, shifted.length)
    Assert.equal(shiftedCopy.from, 30, "shifted span from should be 30")
    Assert.equal(shiftedCopy.to, 80, "shifted span to should be 80")

    // boundByDirection
    const fwd = Span.createWithLength(10, 100)
    Assert.equal(fwd.boundByDirection(Direction.Forward), 110, "forward bound should be to")
    Assert.equal(fwd.boundByDirection(Direction.Backward), 10, "backward bound should be from")

    // negative length throws
    let threwError = false
    try {
        Span.createWithLength(0, -1)
    } catch (e) {
        threwError = true
    }
    Assert.isTrue(threwError, "negative length should throw error")

    console.log("[TEST] Span operations tests passed")
}

function testSizeOperations(): void {
    // constructor with both dimensions
    const size = new Size(100, 200)
    Assert.equal(size.width, 100, "width should be 100")
    Assert.equal(size.height, 200, "height should be 200")

    // constructor with single dimension
    const square = new Size(50)
    Assert.equal(square.width, 50, "square width should be 50")
    Assert.equal(square.height, 50, "square height should be 50 (default)")

    // equals
    const s1 = new Size(10, 20)
    const s2 = new Size(10, 20)
    const s3 = new Size(10, 30)
    Assert.isTrue(s1.equals(s2), "identical sizes should be equal")
    Assert.isFalse(s1.equals(s3), "different sizes should not be equal")

    // copy
    const copy = size.copy()
    Assert.isTrue(copy.equals(size), "copy should equal original")

    // toString
    const str = size.toString()
    Assert.isTrue(str.indexOf("100") >= 0, "toString should contain width")
    Assert.isTrue(str.indexOf("200") >= 0, "toString should contain height")

    // size factory function
    const factorySize = createSize(30, 40)
    Assert.equal(factorySize.width, 30, "factory size width should be 30")
    Assert.equal(factorySize.height, 40, "factory size height should be 40")

    console.log("[TEST] Size operations tests passed")
}

function testOrientationEnum(): void {
    // Orientation values
    Assert.equal(Orientation.Vertical.valueOf(), 0, "Vertical should be 0")
    Assert.equal(Orientation.Horizontal.valueOf(), 1, "Horizontal should be 1")

    console.log("[TEST] Orientation enum tests passed")
}
