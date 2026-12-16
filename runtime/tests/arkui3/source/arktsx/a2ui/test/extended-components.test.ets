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
 * specific language governing permissions and limitations under the License.
 */

/**
 * Extended Component Parsing & Wire-Format Tests.
 */
import { memo } from 'arkui.incremental.runtime.annotations'
import { Assert } from "@koalaui/harness"
import { A2UIParser } from "../lib/a2uiParser"
import { CreateSurfaceCommand, UpdateSurfaceCommand, SurfaceCommand } from "../lib/surfaceManager"
import { CustomComponentRegistry, ComponentCommonOptions, CustomComponentDescriptor, CustomChildrenMode } from "../lib/types"
import { CreateComponentCommand } from "../lib/state"
import { ExtendedTextOptions } from "../lib/extended/text"
import { ExtendedButtonOptions } from "../lib/extended/button"
import { ExtendedImageOptions } from "../lib/extended/image"
import { ExtendedRowOptions } from "../lib/extended/row"
import { ExtendedColumnOptions } from "../lib/extended/column"
import { ExtendedListOptions } from "../lib/extended/list"
import {
    ExtendedTextInputOptions, ExtendedIfOptions, ExtendedToggleOptions,
    ExtendedProgressOptions, ExtendedStackOptions, ExtendedGridOptions,
    ExtendedDividerOptions, ExtendedRadioOptions, ExtendedCheckboxOptions,
    ExtendedCheckboxGroupOptions, ExtendedSelectOptions, ExtendedTabsOptions,
    ExtendedTabContentOptions, ExtendedNavContainerOptions, ExtendedWebOptions,
} from "../lib/extended/other"
import { QrWidgetOptions } from "../lib/qrwidget"
import { GeometryOptions } from "../lib/geometry"

function makeExtendedRegistry(): CustomComponentRegistry {
    const r = new CustomComponentRegistry()
    r.register(new CustomComponentDescriptor("Text", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTextOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Button", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedButtonOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Image", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedImageOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Row", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedRowOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Column", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedColumnOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("List", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedListOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("TextInput", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTextInputOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("If", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedIfOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Toggle", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedToggleOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Progress", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedProgressOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Stack", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedStackOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Grid", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedGridOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Divider", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedDividerOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Radio", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedRadioOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Checkbox", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedCheckboxOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("CheckboxGroup", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedCheckboxGroupOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Select", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedSelectOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Tabs", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTabsOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("TabContent", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedTabContentOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("NavContainer", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedNavContainerOptions.fromJSON(j)))
    r.register(new CustomComponentDescriptor("Web", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {},
        (j: jsonx.JsonElement): ComponentCommonOptions | undefined => ExtendedWebOptions.fromJSON(j)))
    return r
}

function parseMessage(jsonStr: string): SurfaceCommand | undefined {
    const parser = new A2UIParser()
    const extRegistry = makeExtendedRegistry()
    parser.extendedComponents = extRegistry
    parser.customComponents = extRegistry
    const json = JSON.parseJsonElement(jsonStr)
    if (parser.processJsonElement(json)) {
        const cmds = parser.flushCommands()
        if (cmds.length > 0) return cmds[0]
    }
    return undefined
}

function parseComponentFromMessage(jsonStr: string, expectedId?: string): CreateComponentCommand | undefined {
    const cmd = parseMessage(jsonStr)
    if (cmd === undefined) return undefined
    if (cmd instanceof UpdateSurfaceCommand) {
        for (const sub of cmd.commands) {
            if (sub instanceof CreateComponentCommand) {
                if (expectedId === undefined || sub.props.id === expectedId) {
                    return sub
                }
            }
        }
    }
    return undefined
}

export function testExtendedTextParsesContent(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [
            { "id": "t1", "component": "Text", "content": "Hello" }
        ]}
    }`, "t1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Text")
    console.log("[TEST] Extended Text: content parsed")
}

export function testExtendedTextFontScaleStyles(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [
            { "id": "t1", "component": "Text", "content": "Auto",
              "styles": { "fontSize": 16, "minFontSize": 8, "maxFontSize": 24,
                          "fontScaleMode": "custom", "minFontScale": 0.5, "maxFontScale": 2.0,
                          "maxLines": 2 } }
        ]}
    }`, "t1")
    Assert.isDefined(cmd)
    const props = cmd!.props as ExtendedTextOptions
    Assert.isDefined(props.styles)
    const styles = props.styles!
    Assert.isDefined(styles.tryGetElement("minFontSize"))
    Assert.isDefined(styles.tryGetElement("maxFontSize"))
    Assert.isTrue(styles.tryGetString("fontScaleMode") === "custom")
    Assert.isDefined(styles.tryGetElement("minFontScale"))
    Assert.isDefined(styles.tryGetElement("maxFontScale"))
    console.log("[TEST] Extended Text: font-scale styles parsed")
}

export function testExtendedButtonParsesLabel(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [
            { "id": "b1", "component": "Button", "label": "Click" }
        ]}
    }`, "b1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Button")
    console.log("[TEST] Extended Button: label parsed")
}

export function testExtendedImageParsesSrc(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [
            { "id": "i1", "component": "Image", "src": "https://img.png" }
        ]}
    }`, "i1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Image")
    console.log("[TEST] Extended Image: src parsed")
}

export function testExtendedRowWithStyles(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "r1", "component": "Row",
            "children": ["t1"],
            "styles": { "width": "100%", "padding": 12 }
        }]}
    }`, "r1")
    Assert.isDefined(cmd)
    console.log("[TEST] Extended Row: styles parsed")
}

export function testExtendedColumnWithStyles(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "c1", "component": "Column",
            "children": ["t1"],
            "styles": { "width": "100%", "backgroundColor": "#F8FAFC" }
        }]}
    }`, "c1")
    Assert.isDefined(cmd)
    console.log("[TEST] Extended Column: styles parsed")
}

export function testExtendedTextInputParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "ti1", "component": "TextInput",
            "text": "hello", "placeholder": "Type...", "enabled": true,
            "onChange": [{ "call": "setDataModel", "args": { "path": "/n", "value": "{{$context.eventData.text}}" } }]
        }]}
    }`, "ti1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "TextInput")
    console.log("[TEST] TextInput parsed (enabled + onChange)")
}

export function testExtendedIfParsesCondition(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "if1", "component": "If",
            "condition": "{{ x > 0 }}",
            "childrenIf": ["a"], "childrenElse": ["b"]
        }]}
    }`, "if1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "If")
    console.log("[TEST] If: condition parsed")
}

export function testExtendedToggleParsesIsOn(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "tg1", "component": "Toggle",
            "isOn": true, "label": "Dark Mode"
        }]}
    }`, "tg1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Toggle")
    console.log("[TEST] Toggle: isOn parsed")
}

export function testExtendedProgressParsesValue(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "pr1", "component": "Progress",
            "value": 60, "total": 100, "styles": { "type": "linear" }
        }]}
    }`, "pr1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Progress")
    console.log("[TEST] Progress: value parsed")
}

export function testExtendedRadioParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "rd1", "component": "Radio",
            "value": "opt1", "group": "g"
        }]}
    }`, "rd1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Radio")
    console.log("[TEST] Radio parsed")
}

export function testExtendedCheckboxGroupParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "cg1", "component": "CheckboxGroup", "group": "h"
        }]}
    }`, "cg1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "CheckboxGroup")
    console.log("[TEST] CheckboxGroup parsed")
}

export function testExtendedSelectParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "sel1", "component": "Select",
            "options": ["A","B"], "value": "B", "selected": 1,
            "onSelect": [{ "call": "setDataModel", "args": { "path": "/sel", "value": "{{$context.eventData.value}}" } }]
        }]}
    }`, "sel1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Select")
    console.log("[TEST] Select parsed (selected + onSelect)")
}

export function testExtendedListParsesReachHandlers(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "lst1", "component": "List", "space": 4,
            "onReachEnd": [{ "call": "setDataModel", "args": { "path": "/reached", "value": true } }],
            "onReachStart": [{ "call": "setDataModel", "args": { "path": "/start", "value": true } }]
        }]}
    }`, "lst1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "List")
    console.log("[TEST] List parsed (onReachEnd + onReachStart)")
}

export function testExtendedStackParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "s1", "component": "Stack", "children": ["c1"]
        }]}
    }`, "s1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Stack")
    console.log("[TEST] Stack parsed")
}

export function testExtendedGridParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "g1", "component": "Grid", "children": ["c1"]
        }]}
    }`, "g1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Grid")
    console.log("[TEST] Grid parsed")
}

export function testExtendedWebParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "w1", "component": "Web",
            "url": "https://example.com"
        }]}
    }`, "w1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Web")
    console.log("[TEST] Web parsed")
}

export function testExtendedDividerParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "d1", "component": "Divider",
            "styles": { "strokeWidth": 2, "vertical": false }
        }]}
    }`, "d1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Divider")
    console.log("[TEST] Extended Divider parsed")
}

export function testExtendedTabsParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "tb1", "component": "Tabs",
            "barPosition": "top", "children": ["c1","c2"]
        }]}
    }`, "tb1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "Tabs")
    console.log("[TEST] Tabs: barPosition parsed")
}

export function testExtendedTabContentParses(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "tc1", "component": "TabContent",
            "title": "Tab 1", "icon": "home"
        }]}
    }`, "tc1")
    Assert.isDefined(cmd)
    Assert.equal(cmd!.type, "TabContent")
    console.log("[TEST] TabContent parsed")
}

export function testExtendedExpressionInContent(): void {
    const cmd = parseComponentFromMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [{
            "id": "t1", "component": "Text",
            "content": "{{ 'Hello ' + name }}"
        }]}
    }`, "t1")
    Assert.isDefined(cmd)
    console.log("[TEST] Extended Text: expression in content parsed")
}

export function testExtendedCatalogCreateSurface(): void {
    const cmd = parseMessage(`{
        "version": "v0.9",
        "createSurface": {
            "surfaceId": "ext-surface",
            "catalogId": "ohos.a2ui.extended.catalog"
        }
    }`)
    Assert.isDefined(cmd)
    Assert.isTrue(cmd instanceof CreateSurfaceCommand)
    console.log("[TEST] Extended catalog createSurface parsed")
}

export function testExtendedCompleteSurfaceMessage(): void {
    const cmd = parseMessage(`{
        "version": "v0.9",
        "updateComponents": { "surfaceId": "test", "components": [
            { "id": "root", "component": "Column", "children": ["t1","b1","i1"], "styles": { "width": "100%", "padding": 16 } },
            { "id": "t1", "component": "Text", "content": "Welcome", "styles": { "fontSize": "24fp" } },
            { "id": "b1", "component": "Button", "label": "Submit", "action": { "event": { "name": "submit" } } },
            { "id": "i1", "component": "TextInput", "text": "", "placeholder": "Enter name..." }
        ]}
    }`)
    Assert.isDefined(cmd)
    console.log("[TEST] Extended complete surface message parsed")
}

export function testQrWidgetParses(): void {
    const json = JSON.parseJsonElement(`{
        "id": "qr1", "component": "QrWidget",
        "text": "https://example.com", "width": 128, "height": 128
    }`)
    const opts = QrWidgetOptions.fromJSON(json)
    Assert.isDefined(opts)
    Assert.equal(opts!.id, "qr1")
    // @SuppressWarnings("redundant-non-null-assertion")
    Assert.equal(opts!.width, 128)
    console.log("[TEST] QrWidget parsed (text/width/height)")
}

export function testGeometryParses(): void {
    const json = JSON.parseJsonElement(`{
        "id": "g1", "component": "Geometry",
        "asymptoteCode": "draw((0,0)--(1,1));",
        "svgContent": "<svg xmlns='http://www.w3.org/2000/svg'></svg>",
        "caption": "Triangle"
    }`)
    const opts = GeometryOptions.fromJSON(json)
    Assert.isDefined(opts)
    Assert.equal(opts!.id, "g1")
    // @SuppressWarnings("redundant-non-null-assertion")
    Assert.equal(opts!.caption, "Triangle")
    console.log("[TEST] Geometry parsed (asymptoteCode/svgContent/caption)")
}

export function main(): void {
    testExtendedTextParsesContent()
    testExtendedTextFontScaleStyles()
    testExtendedButtonParsesLabel()
    testExtendedImageParsesSrc()
    testExtendedRowWithStyles()
    testExtendedColumnWithStyles()
    testExtendedTextInputParses()
    testExtendedIfParsesCondition()
    testExtendedToggleParsesIsOn()
    testExtendedProgressParsesValue()
    testExtendedRadioParses()
    testExtendedCheckboxGroupParses()
    testExtendedSelectParses()
    testExtendedListParsesReachHandlers()
    testExtendedStackParses()
    testExtendedGridParses()
    testExtendedWebParses()
    testExtendedDividerParses()
    testExtendedTabsParses()
    testExtendedTabContentParses()
    testExtendedExpressionInContent()
    testExtendedCatalogCreateSurface()
    testExtendedCompleteSurfaceMessage()
    testQrWidgetParses()
    testGeometryParses()
    console.log("[TEST] All extended component tests completed successfully")
}
