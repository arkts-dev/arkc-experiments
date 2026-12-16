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

import { Assert } from "@koalaui/harness"
import { A2UIParser } from "../lib/a2uiParser"
import { UpdateSurfaceCommand } from "../lib/surfaceManager"
import { CreateComponentCommand, AttachComponentCommand } from "../lib/state"
import { CatalogComponentCommonOptions, CustomComponentRegistry } from "../lib/types"
import { registerBuiltinComponents } from "../lib/renderer"
import { AdaptiveGridOptions, AdaptiveGridDirection } from "../lib/adaptiveGrid"
import { CardOptions } from "../lib/card"
import { STANDARD_COMPONENT_NAMES } from "../lib/catalog/catalogs"
import { isKnownComponentType } from "../lib/schema/schemaValidator"

export function main(): void {
    testAdaptiveGridOptionsParse()
    testAdaptiveGridCommonSpans()
    testAdaptiveGridWireParse()
    testAdaptiveGridCatalogMembership()
    console.log("[TEST] adaptivegrid tests passed")
}

function testAdaptiveGridOptionsParse(): void {
    const opts = AdaptiveGridOptions.fromJSON(JSON.parseJsonElement(
        '{"id":"g1","component":"AdaptiveGrid","minCellWidth":140,"columnsGap":8,"rowsGap":12}'))
    Assert.notEqual(opts, undefined)
    Assert.equal(opts!.id, "g1")
    Assert.equal(opts.direction, AdaptiveGridDirection.Vertical)
    Assert.equal(opts.minCellWidth, 140)
    Assert.equal(opts.columnsGap, 8)
    Assert.equal(opts.rowsGap, 12)
    Assert.equal(opts.minCellHeight, undefined)

    const optsHorizontal = AdaptiveGridOptions.fromJSON(JSON.parseJsonElement(
        '{"id":"g2","component":"AdaptiveGrid","direction":"horizontal","minCellHeight":96}'))
    Assert.notEqual(optsHorizontal, undefined)
    Assert.equal(optsHorizontal!.direction, AdaptiveGridDirection.Horizontal)
    Assert.equal(optsHorizontal.minCellHeight, 96)
    Assert.equal(optsHorizontal.minCellWidth, undefined)

    // Unknown direction string keeps the Vertical default
    const optsUnknownDirection = AdaptiveGridOptions.fromJSON(JSON.parseJsonElement(
        '{"id":"g3","component":"AdaptiveGrid","direction":"diagonal","minCellWidth":80}'))
    Assert.notEqual(optsUnknownDirection, undefined)
    Assert.equal(optsUnknownDirection!.direction, AdaptiveGridDirection.Vertical)

    // Invalid numbers are dropped, not stored: negative min-cell, negative gap
    const optsInvalid = AdaptiveGridOptions.fromJSON(JSON.parseJsonElement(
        '{"id":"g4","component":"AdaptiveGrid","minCellWidth":-5,"columnsGap":-1,"rowsGap":0.5}'))
    Assert.notEqual(optsInvalid, undefined)
    Assert.equal(optsInvalid!.minCellWidth, undefined)
    Assert.equal(optsInvalid.columnsGap, undefined)
    Assert.equal(optsInvalid.rowsGap, 0.5)

    // Both min-cells are preserved; render picks the direction-appropriate one
    const optsBoth = AdaptiveGridOptions.fromJSON(JSON.parseJsonElement(
        '{"id":"g5","component":"AdaptiveGrid","minCellWidth":120,"minCellHeight":90}'))
    Assert.notEqual(optsBoth, undefined)
    Assert.equal(optsBoth!.minCellWidth, 120)
    Assert.equal(optsBoth.minCellHeight, 90)

    // Missing id fails the common-options contract
    const optsNoId = AdaptiveGridOptions.fromJSON(JSON.parseJsonElement(
        '{"component":"AdaptiveGrid","minCellWidth":120}'))
    Assert.equal(optsNoId, undefined)

    console.log("[TEST] testAdaptiveGridOptionsParse passed")
}

function testAdaptiveGridCommonSpans(): void {
    // Spans are common catalog properties (like weight), parsed for every component
    const common = CatalogComponentCommonOptions.fromJSON(JSON.parseJsonElement(
        '{"id":"c1","component":"Card","columnSpan":2,"rowSpan":3}'))
    Assert.notEqual(common, undefined)
    Assert.equal(common!.columnSpan, 2)
    Assert.equal(common.rowSpan, 3)

    // Invalid spans are dropped: zero, negative, fractional
    const invalid = CatalogComponentCommonOptions.fromJSON(JSON.parseJsonElement(
        '{"id":"c2","component":"Card","columnSpan":0,"rowSpan":1.5}'))
    Assert.notEqual(invalid, undefined)
    Assert.equal(invalid!.columnSpan, undefined)
    Assert.equal(invalid.rowSpan, undefined)

    // Builtin options carry the common spans through their fromJSON copy
    const card = CardOptions.fromJSON(JSON.parseJsonElement(
        '{"id":"c3","component":"Card","columnSpan":2}'))
    Assert.notEqual(card, undefined)
    Assert.equal(card!.columnSpan, 2)
    Assert.equal(card.rowSpan, undefined)

    console.log("[TEST] testAdaptiveGridCommonSpans passed")
}

function testAdaptiveGridWireParse(): void {
    const parser = new A2UIParser()
    parser.customComponents = registerBuiltinRegistry()
    const json = JSON.parseJsonElement(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [
            { "id": "grid1", "component": "AdaptiveGrid",
              "minCellWidth": 140, "columnsGap": 8, "rowsGap": 8,
              "children": ["c1", "c2", "hero"] },
            { "id": "hero", "component": "Card", "columnSpan": 2 }
        ]}
    }`)
    Assert.isTrue(parser.processJsonElement(json))
    const cmds = parser.flushCommands()
    Assert.isTrue(cmds.length > 0)
    Assert.isTrue(cmds[0] instanceof UpdateSurfaceCommand)

    const update = cmds[0] as UpdateSurfaceCommand
    let created: CreateComponentCommand | undefined = undefined
    let heroProps: CardOptions | undefined = undefined
    let attachedCount = 0
    for (const sub of update.commands) {
        if (sub instanceof CreateComponentCommand && sub.props.id === "grid1") {
            created = sub
        }
        if (sub instanceof CreateComponentCommand && sub.props.id === "hero") {
            heroProps = sub.props as CardOptions
        }
        if (sub instanceof AttachComponentCommand && sub.parentId === "grid1") {
            attachedCount++
        }
    }
    Assert.notEqual(created, undefined)
    Assert.equal(created!.type, "AdaptiveGrid")
    Assert.isTrue(created.props instanceof AdaptiveGridOptions)
    const props = created.props as AdaptiveGridOptions
    Assert.equal(props.minCellWidth, 140)
    Assert.equal(props.columnsGap, 8)
    Assert.equal(props.direction, AdaptiveGridDirection.Vertical)
    Assert.equal(attachedCount, 3)

    // The spanned child carries its common span through the wire parse
    Assert.notEqual(heroProps, undefined)
    // @SuppressWarnings("constant-condition")
    Assert.isTrue(heroProps! instanceof CardOptions)
    Assert.equal(heroProps.columnSpan, 2)
    Assert.equal(heroProps.rowSpan, undefined)

    console.log("[TEST] testAdaptiveGridWireParse passed")
}

function registerBuiltinRegistry(): CustomComponentRegistry {
    const registry = new CustomComponentRegistry()
    registerBuiltinComponents(registry)
    return registry
}

function testAdaptiveGridCatalogMembership(): void {
    Assert.isTrue(isKnownComponentType("AdaptiveGrid"))
    Assert.isTrue(STANDARD_COMPONENT_NAMES.indexOf("AdaptiveGrid") >= 0)

    // GridItem is no longer a wire component — cells are implicit, spans are common props
    Assert.isFalse(isKnownComponentType("GridItem"))
    Assert.isTrue(STANDARD_COMPONENT_NAMES.indexOf("GridItem") < 0)

    console.log("[TEST] testAdaptiveGridCatalogMembership passed")
}
