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
import { Length, Lengths, LengthType } from "../../../lib/graphics/length"
import { GridDirection, isReverseGridDirection, isVerticalGridDirection, orientationFromGridDirection } from "../../../lib/layout/gridDirection"
import { GridItemNode } from "../../../lib/layout/gridItem"
import { GridLineConverterImpl, GridLineBound, IDENTITY_GRID_LINE_CONVERTER } from "../../../lib/layout/gridLineConverter"
import { Orientation } from "../../../lib/layout/policy"
import { AdaptiveMode } from "../../../lib/layout/gridAdaptiveMode"
import { IntegerRange } from "../../../lib/layout/IntegerRange"

export async function testGrid(): Promise<void> {
    testLength()
    testLengths()
    testGridDirection()
    testGridItemNode()
    testGridLineConverter()
    testIdentityGridLineConverter()
    testAdaptiveMode()
    console.log("[TEST] Grid tests completed successfully")
}

function testLength(): void {
    // static factories
    const dp0 = Length.dp(0)
    Assert.equal(dp0.value, 0, "dp(0) value should be 0")
    Assert.equal(dp0.type, LengthType.Pixels, "dp(0) type should be Pixels")

    const dp10 = Length.dp(10)
    Assert.equal(dp10.value, 10, "dp(10) value should be 10")
    Assert.equal(dp10.type, LengthType.Pixels, "dp(10) type should be Pixels")

    const pct50 = Length.pct(50)
    Assert.equal(pct50.value, 50, "pct(50) value should be 50")
    Assert.equal(pct50.type, LengthType.Percents, "pct(50) type should be Percents")

    const fr1 = Length.fr(1)
    Assert.equal(fr1.value, 1, "fr(1) value should be 1")
    Assert.equal(fr1.type, LengthType.Fractions, "fr(1) type should be Fractions")

    // static constants
    Assert.isTrue(Length.Min.equals(Length.dp(0)), "Min should equal dp(0)")
    Assert.isTrue(Length.Max.equals(Length.pct(100)), "Max should equal pct(100)")
    Assert.isTrue(Length.One.equals(Length.fr(1)), "One should equal fr(1)")
    Assert.isTrue(Length.Two.equals(Length.fr(2)), "Two should equal fr(2)")

    // dp(0) returns Min singleton
    Assert.isTrue(Length.dp(0) === Length.Min, "dp(0) should be Min singleton")
    // pct(100) returns Max singleton
    Assert.isTrue(Length.pct(100) === Length.Max, "pct(100) should be Max singleton")
    // fr(1) returns One singleton
    Assert.isTrue(Length.fr(1) === Length.One, "fr(1) should be One singleton")

    // parse
    const parsedPx = Length.parse("50")
    Assert.equal(parsedPx.value, 50, "parse('50') value should be 50")
    Assert.equal(parsedPx.type, LengthType.Pixels, "parse('50') type should be Pixels")

    const parsedPct = Length.parse("50%")
    Assert.equal(parsedPct.value, 50, "parse('50%') value should be 50")
    Assert.equal(parsedPct.type, LengthType.Percents, "parse('50%') type should be Percents")

    const parsedFr = Length.parse("2fr", true)
    Assert.equal(parsedFr.value, 2, "parse('2fr') value should be 2")
    Assert.equal(parsedFr.type, LengthType.Fractions, "parse('2fr') type should be Fractions")

    // parse without allowFractions treats 'fr' as pixels parse error
    // (parseNumber would handle it, so just verify basic parse)

    // equivalent
    Assert.isTrue(Length.equivalent(Length.dp(10), Length.dp(10)), "equivalent dp values")
    Assert.isFalse(Length.equivalent(Length.dp(10), Length.dp(20)), "non-equivalent dp values")
    Assert.isFalse(Length.equivalent(Length.dp(10), Length.pct(10)), "different types not equivalent")

    // equals
    Assert.isTrue(Length.dp(5).equals(Length.dp(5)), "same dp values should be equal")
    Assert.isFalse(Length.dp(5).equals(Length.dp(10)), "different dp values should not be equal")
    Assert.isFalse(Length.dp(5).equals(undefined), "should not equal undefined")

    // constructor rejects negative values
    let threw = false
    try {
        new Length(LengthType.Pixels, -1)
    } catch (e) {
        threw = true
    }
    Assert.isTrue(threw, "negative value should throw")

    // constructor rejects non-finite values
    threw = false
    try {
        new Length(LengthType.Pixels, Infinity)
    } catch (e) {
        threw = true
    }
    Assert.isTrue(threw, "Infinity value should throw")

    // toString
    const str = Length.dp(42).toString()
    Assert.isTrue(str.indexOf("42") >= 0, "toString should contain value")
    Assert.isTrue(str.indexOf("Pixels") >= 0, "toString should contain type name")

    console.log("[TEST] Length tests passed")
}

function testLengths(): void {
    // create with individual lengths
    const lengths = Lengths.create(Length.dp(100), Length.pct(50), Length.fr(1))
    Assert.equal(lengths.count, 3, "count should be 3")
    Assert.equal(lengths.pixels, 100, "pixels should be 100")
    Assert.equal(lengths.percents, 50, "percents should be 50")
    Assert.equal(lengths.fractions, 1, "fractions should be 1")

    // createEqual
    const equal = Lengths.createEqual(4)
    Assert.equal(equal.count, 4, "createEqual(4) count should be 4")
    Assert.equal(equal.fractions, 4, "createEqual(4) fractions should be 4")
    Assert.equal(equal.pixels, 0, "createEqual(4) pixels should be 0")

    // createEqual rejects invalid count
    let threw = false
    try {
        Lengths.createEqual(0)
    } catch (e) {
        threw = true
    }
    Assert.isTrue(threw, "createEqual(0) should throw")

    threw = false
    try {
        Lengths.createEqual(-1)
    } catch (e) {
        threw = true
    }
    Assert.isTrue(threw, "createEqual(-1) should throw")

    // parse template string
    const parsed = Lengths.parse("1fr 1fr 1fr")
    Assert.equal(parsed.count, 3, "parsed 3 columns")
    Assert.equal(parsed.fractions, 3, "parsed fractions should be 3")

    const parsedMixed = Lengths.parse("100 50% 1fr")
    Assert.equal(parsedMixed.count, 3, "mixed parsed count should be 3")
    Assert.equal(parsedMixed.pixels, 100, "mixed pixels should be 100")
    Assert.equal(parsedMixed.percents, 50, "mixed percents should be 50")
    Assert.equal(parsedMixed.fractions, 1, "mixed fractions should be 1")

    // getAllPixels
    const px = Lengths.create(Length.dp(100), Length.dp(200))
    const allPx = px.getAllPixels(0)
    Assert.equal(allPx[0], 100, "first pixel should be 100")
    Assert.equal(allPx[1], 200, "second pixel should be 200")

    // getPixelsFor with fractions
    const fr = Lengths.create(Length.fr(1), Length.fr(1))
    const pxFor = fr.getPixelsFor(0, 200)
    Assert.equal(pxFor, 100, "1fr of 200 should be 100")

    // getPixelsFor with percents
    const pct = Lengths.create(Length.pct(50))
    const pctPx = pct.getPixelsFor(0, 200)
    Assert.equal(pctPx, 100, "50% of 200 should be 100")

    // gap
    const withGap = Lengths.createEqual(3)
    withGap.gap = Length.dp(10)
    Assert.equal(withGap.getPixelsForGap(0), 10, "gap should be 10")
    // gap pixels contribution: (count-1) * gap.value = 2 * 10 = 20
    Assert.equal(withGap.pixels, 20, "gap pixels contribution should be 20")

    // create empty
    const empty = Lengths.create()
    Assert.equal(empty.count, 0, "empty count should be 0")
    Assert.equal(empty.pixels, 0, "empty pixels should be 0")

    console.log("[TEST] Lengths tests passed")
}

function testGridDirection(): void {
    // enum values
    Assert.equal(GridDirection.Row.valueOf(), 0, "Row should be 0")
    Assert.equal(GridDirection.RowReverse.valueOf(), 1, "RowReverse should be 1")
    Assert.equal(GridDirection.Column.valueOf(), 2, "Column should be 2")
    Assert.equal(GridDirection.ColumnReverse.valueOf(), 3, "ColumnReverse should be 3")

    // orientationFromGridDirection
    Assert.equal(orientationFromGridDirection(GridDirection.Row), Orientation.Vertical, "Row -> Vertical scroll")
    Assert.equal(orientationFromGridDirection(GridDirection.RowReverse), Orientation.Vertical, "RowReverse -> Vertical scroll")
    Assert.equal(orientationFromGridDirection(GridDirection.Column), Orientation.Horizontal, "Column -> Horizontal scroll")
    Assert.equal(orientationFromGridDirection(GridDirection.ColumnReverse), Orientation.Horizontal, "ColumnReverse -> Horizontal scroll")

    // isVerticalGridDirection
    Assert.isTrue(isVerticalGridDirection(GridDirection.Row), "Row is vertical")
    Assert.isTrue(isVerticalGridDirection(GridDirection.RowReverse), "RowReverse is vertical")
    Assert.isFalse(isVerticalGridDirection(GridDirection.Column), "Column is not vertical")
    Assert.isFalse(isVerticalGridDirection(GridDirection.ColumnReverse), "ColumnReverse is not vertical")

    // isReverseGridDirection
    Assert.isFalse(isReverseGridDirection(GridDirection.Row), "Row is not reverse")
    Assert.isTrue(isReverseGridDirection(GridDirection.RowReverse), "RowReverse is reverse")
    Assert.isFalse(isReverseGridDirection(GridDirection.Column), "Column is not reverse")
    Assert.isTrue(isReverseGridDirection(GridDirection.ColumnReverse), "ColumnReverse is reverse")

    // RTL affects Row but not Column
    Assert.isTrue(isReverseGridDirection(GridDirection.Row, true), "Row + RTL is reverse")
    Assert.isFalse(isReverseGridDirection(GridDirection.RowReverse, true), "RowReverse + RTL is not reverse")
    Assert.isFalse(isReverseGridDirection(GridDirection.Column, true), "Column + RTL is not reverse")

    console.log("[TEST] GridDirection tests passed")
}

function testGridItemNode(): void {
    const node = new GridItemNode()

    // defaults
    Assert.equal(GridItemNode.getColumnSpan(node), 1, "default columnSpan should be 1")
    Assert.equal(GridItemNode.getRowSpan(node), 1, "default rowSpan should be 1")

    // setColumnSpan
    node.setColumnSpan(3)
    Assert.equal(GridItemNode.getColumnSpan(node), 3, "columnSpan should be 3 after set")

    // setRowSpan
    node.setRowSpan(2)
    Assert.equal(GridItemNode.getRowSpan(node), 2, "rowSpan should be 2 after set")

    // set same value is no-op
    node.setColumnSpan(3)
    Assert.equal(GridItemNode.getColumnSpan(node), 3, "same value should be no-op")

    // rejects zero
    let threw = false
    try {
        node.setColumnSpan(0)
    } catch (e) {
        threw = true
    }
    Assert.isTrue(threw, "columnSpan 0 should throw")

    // rejects negative
    threw = false
    try {
        node.setRowSpan(-1)
    } catch (e) {
        threw = true
    }
    Assert.isTrue(threw, "rowSpan -1 should throw")

    // rejects non-integer
    threw = false
    try {
        node.setColumnSpan(1.5)
    } catch (e) {
        threw = true
    }
    Assert.isTrue(threw, "columnSpan 1.5 should throw")

    // getColumnSpan/getRowSpan for non-GridItemNode returns 1
    // (can't easily create a ComponentNode without a type, so just verify the static methods exist)

    console.log("[TEST] GridItemNode tests passed")
}

function testGridLineConverter(): void {
    // 3 columns, 4 rows, vertical orientation (Row direction)
    const converter = new GridLineConverterImpl(3, 4, Orientation.Vertical)

    // toLineIndex: maps item to its line (row in vertical)
    Assert.equal(converter.toLineIndex(0), 0, "item 0 -> line 0")
    Assert.equal(converter.toLineIndex(1), 0, "item 1 -> line 0")
    Assert.equal(converter.toLineIndex(2), 0, "item 2 -> line 0")
    Assert.equal(converter.toLineIndex(3), 1, "item 3 -> line 1")
    Assert.equal(converter.toLineIndex(5), 1, "item 5 -> line 1")
    Assert.equal(converter.toLineIndex(6), 2, "item 6 -> line 2")

    // alignIndex
    Assert.equal(converter.alignIndex(0, GridLineBound.Start), 0, "align start of item 0 -> 0")
    Assert.equal(converter.alignIndex(0, GridLineBound.End), 2, "align end of item 0 -> 2")
    Assert.equal(converter.alignIndex(3, GridLineBound.Start), 3, "align start of item 3 -> 3")
    Assert.equal(converter.alignIndex(3, GridLineBound.End), 5, "align end of item 3 -> 5")
    Assert.equal(converter.alignIndex(4, GridLineBound.Start), 3, "align start of item 4 -> 3")
    Assert.equal(converter.alignIndex(4, GridLineBound.End), 5, "align end of item 4 -> 5")

    // toItemIndex
    Assert.equal(converter.toItemIndex(0), 2, "line 0 -> last item of line 0 = 2")
    Assert.equal(converter.toItemIndex(1), 5, "line 1 -> last item of line 1 = 5")

    // toPhaseIndex
    Assert.equal(converter.toPhaseIndex(0), 0, "phase index of item 0")
    Assert.equal(converter.toPhaseIndex(3), 1, "phase index of item 3")
    Assert.equal(converter.toPhaseIndex(6), 2, "phase index of item 6")

    // alignRange
    const range = IntegerRange.createWithRange(1, 7)
    converter.alignRange(range, GridLineBound.Start)
    Assert.equal(range.first, 0, "after align start, first should be 0")
    const range2 = IntegerRange.createWithRange(0, 7)
    converter.alignRange(range2, GridLineBound.End)
    Assert.equal(range2.last, 8, "after align end, last should be 8")

    // noop for lineSize <= 1
    const single = new GridLineConverterImpl(1, 1, Orientation.Vertical)
    Assert.equal(single.toLineIndex(5), 5, "single column noop")
    Assert.equal(single.alignIndex(5, GridLineBound.Start), 5, "single column align noop")

    // noop for negative index
    Assert.equal(converter.toLineIndex(-1), -1, "negative index noop")

    // horizontal orientation: 3 columns, 2 rows
    const hConverter = new GridLineConverterImpl(3, 2, Orientation.Horizontal)
    Assert.equal(hConverter.toLineIndex(0), 0, "horizontal item 0 -> line 0")
    Assert.equal(hConverter.toLineIndex(1), 0, "horizontal item 1 -> line 0")
    Assert.equal(hConverter.toLineIndex(2), 1, "horizontal item 2 -> line 1")

    console.log("[TEST] GridLineConverter tests passed")
}

function testIdentityGridLineConverter(): void {
    // Identity converter returns items unchanged
    Assert.equal(IDENTITY_GRID_LINE_CONVERTER.toLineIndex(5), 5, "identity toLineIndex")
    Assert.equal(IDENTITY_GRID_LINE_CONVERTER.toItemIndex(5), 5, "identity toItemIndex")
    Assert.equal(IDENTITY_GRID_LINE_CONVERTER.toPhaseIndex(5), 0, "identity toPhaseIndex returns 0")
    Assert.equal(IDENTITY_GRID_LINE_CONVERTER.alignIndex(5, GridLineBound.Start), 5, "identity alignIndex")

    // alignRange is no-op
    const range = IntegerRange.createWithRange(3, 7)
    IDENTITY_GRID_LINE_CONVERTER.alignRange(range, GridLineBound.Start)
    Assert.equal(range.first, 3, "identity alignRange is no-op")

    console.log("[TEST] IdentityGridLineConverter tests passed")
}

function testAdaptiveMode(): void {
    // enum values
    Assert.equal(AdaptiveMode.Off.valueOf(), 0, "Off should be 0")
    Assert.equal(AdaptiveMode.Repeat.valueOf(), 1, "Repeat should be 1")
    Assert.equal(AdaptiveMode.MinSize.valueOf(), 2, "MinSize should be 2")
    Assert.equal(AdaptiveMode.MaxSize.valueOf(), 3, "MaxSize should be 3")
    Assert.equal(AdaptiveMode.AutoGap.valueOf(), 4, "AutoGap should be 4")
    Assert.equal(AdaptiveMode.RepeatSplit.valueOf(), 5, "RepeatSplit should be 5")
    Assert.equal(AdaptiveMode.MinSizeSplit.valueOf(), 6, "MinSizeSplit should be 6")
    Assert.equal(AdaptiveMode.MaxSizeSplit.valueOf(), 7, "MaxSizeSplit should be 7")

    console.log("[TEST] AdaptiveMode tests passed")
}
