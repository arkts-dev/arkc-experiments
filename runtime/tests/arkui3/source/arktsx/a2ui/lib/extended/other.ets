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

/**
 * Extended components for the HarmonyOS Extension Protocol.
 * Each uses ArkUI primitives wired through the A2UI dynamic value system.
 */

import { Runtime } from "arkruntime";

import { memo } from 'arkui.incremental.runtime.annotations'
import { RepeatByArray, remember, memoBind, contextLocalScope, rememberMutableState, MutableState, toCallsiteID } from 'arkui.incremental.runtime'
import {
    UseStyle, Color, SizePolicy, Text as ArkText, ToggleButton,
    TextField as ArkTextField, rememberTextFieldState,
    CheckBox as ArkCheckBox, RadioButton as ArkRadioButton, CheckBoxShape,
    CheckedButtonStyle, Component, Container, Flow, OnClick, ThemeStyle, AmbientTheme, ImageByPathSVG,
    ComboBox, rememberComboBoxState,
    FontScaleMode,

} from "arktsx.ui"

import { Alignment, indents, Column as ArkColumn, RoundedCorners } from "arktsx.ui"

import { Swipe, Orientation } from "arktsx.ui"

import { TabController, TabDescriptor, BasicFlowTabs, ScrollableBasicFlowTabs, ScrollableFlowStyle } from "arktsx.ui"

import { CurrentTabSelected, CurrentTabSelectOnClick } from "arktsx.ui"

import { PointerEvent, FontStyle } from 'arktsx.graphics'

import { ComponentCommonOptions, DynamicParser, DynamicString, DynamicBoolean, DynamicNumber, DynamicType, DynamicValue, DynamicTypeChecker, Expression, DataBinding, DynamicPrimitiveValue } from "../types"

import { currentDynamicValueResolver, currentSurfaceState } from "../state"


import { applyStylesFromJson } from "../styles/styleApplier"

import { parseStyles } from "../styles/styleParser"

import { parseStylesField, parseEventHandlers, EventHandlerChain, parseHexColor, getHexColor, EventContext } from "./common"

import { renderChild } from "../renderer"

import { parseIconName } from "../icon"
import { getIconSvgPath } from "../icon-svgs"

// ═══════════════════════════════════════════════════════════════

// TextInput — wraps ArkUITextField with two-way value binding

// ═══════════════════════════════════════════════════════════════

export class ExtendedTextInputOptions extends ComponentCommonOptions {

    text?: DynamicString
    placeholder?: string
    type?: string
    maxLength?: number
    enabled?: DynamicBoolean
    styles?: jsonx.JsonElement
    onChange?: EventHandlerChain
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedTextInputOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedTextInputOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const textElem = jsonElement.tryGetElement("text")
        if (textElem !== undefined) options.text = DynamicParser.parseDynamicString(textElem)
        const phElem = jsonElement.tryGetElement("placeholder")
        if (phElem !== undefined && phElem.jsonType === jsonx.JsonType.JsonString) options.placeholder = phElem.asString()
        const typeElem = jsonElement.tryGetElement("type")
        if (typeElem !== undefined && typeElem.jsonType === jsonx.JsonType.JsonString) options.type = typeElem.asString()
        const mlElem = jsonElement.tryGetElement("maxLength")
        if (mlElem !== undefined && mlElem.jsonType === jsonx.JsonType.JsonNumber) options.maxLength = mlElem.asDouble()
        const enabledElem = jsonElement.tryGetElement("enabled")
        if (enabledElem !== undefined) options.enabled = DynamicParser.parseDynamicBoolean(enabledElem)
        options.styles = parseStylesField(jsonElement)
        options.onChange = parseEventHandlers(jsonElement, "onChange")
        return options
    }

}

@memo
export function ExtendedTextInput(options: ExtendedTextInputOptions): void {
    let resolver = currentDynamicValueResolver()
    let surfaceState = currentSurfaceState()
    const initialText = options.text !== undefined ? resolver.resolveDynamicString(options.text as DynamicString) ?? "" : ""
    const input = rememberTextFieldState(initialText)
    const placeholder = options.placeholder ?? ""
    // Map type to single/multi line
    const typeStr = options.type ?? ""
    const isLongText = typeStr === "longtext" || typeStr === "multiline"
    const enabledVal = options.enabled
    const isEnabled = enabledVal !== undefined ? (resolver.resolveDynamicValueNonMemo(enabledVal, DynamicType.BooleanType) ?? true) : true
    // Font auto-scale fields parsed from styles.
    const styles = options.styles
    const minFontSize = styles !== undefined ? parseNum(styles, "minFontSize") : undefined
    const maxFontSize = styles !== undefined ? parseNum(styles, "maxFontSize") : undefined
    const fontScaleMode = styles !== undefined ? parseFontScaleMode(styles) : undefined
    const minFontScale = styles !== undefined ? parseNum(styles, "minFontScale") : undefined
    const maxFontScale = styles !== undefined ? parseNum(styles, "maxFontScale") : undefined
    // Layout styles applied at the @memo top level intentionally — they are layout
    // properties (width, height, margins) meant to affect the parent's layout of this
    // slot, the same as UseStyle({ sizePolicy }). Visual style scoping is handled by
    // the ArkUI primitive's own style parameters.
    ArkTextField(input, {
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        placeholderText: placeholder,
        oneline: !isLongText,
        copyable: true,
        pasteable: true,
        minFontSize: minFontSize,
        maxFontSize: maxFontSize,
        fontScaleMode: fontScaleMode,
        minFontScale: minFontScale,
        maxFontScale: maxFontScale,
        onValueChanged: (newValue: string): void => {
            // @SuppressWarnings("implicit-truthiness")
            if (!isEnabled) return  // spec: enabled=false disables interaction
            if (options.text !== undefined) {
                resolver.updateDynamicString(options.text as DynamicString, newValue)
            }
            if (options.onChange !== undefined) {
                const ctx: EventContext = { componentId: options.id, eventData: new Map<string, DynamicPrimitiveValue>() }
                ctx.eventData!.set("text", newValue)
                options.onChange!.wire(resolver, surfaceState, ctx)()
            }
        }
    }) {
        if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
    }

}

// ═══════════════════════════════════════════════════════════════

// If — conditional rendering using expression engine

// ═══════════════════════════════════════════════════════════════

export class ExtendedIfOptions extends ComponentCommonOptions {

    condition?: DynamicBoolean
    childrenIf: string[] = []
    childrenElse: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedIfOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedIfOptions()
        options.id = base.id; options.rawJson = jsonElement
        const condElem = jsonElement.tryGetElement("condition")
        if (condElem !== undefined) {
            options.condition = DynamicParser.parseDynamicBoolean(condElem)
        }
        const ifElem = jsonElement.tryGetElement("childrenIf")
        if (ifElem !== undefined && ifElem.jsonType === jsonx.JsonType.JsonArray) options.childrenIf = parseStringArray(ifElem.asArray())
        const elseElem = jsonElement.tryGetElement("childrenElse")
        if (elseElem !== undefined && elseElem.jsonType === jsonx.JsonType.JsonArray) options.childrenElse = parseStringArray(elseElem.asArray())
        return options
    }

}

@memo

export function ExtendedIf(options: ExtendedIfOptions): void {
    const resolver = currentDynamicValueResolver()
    // resolveDynamicBoolean(cond) read in this @memo subscribes it to the underlying
    // MutableState, so the branch swaps reactively. Render via RepeatByArray keyed by
    // child id (a branch swap changes the ids → every slot recomputes).
    const cond = options.condition
    const showThen = cond !== undefined ? (resolver.resolveDynamicBoolean(cond) ?? true) : true
    RepeatByArray<string>(
        showThen ? options.childrenIf : options.childrenElse,
        (child: string, _idx: int): int => toCallsiteID(child),
        (child: string, _idx: int): void => { renderChild(child) }
    )
}

// ═══════════════════════════════════════════════════════════════

// Toggle — uses ToggleButton from the framework

// ═══════════════════════════════════════════════════════════════

export class ExtendedToggleOptions extends ComponentCommonOptions {

    isOn?: DynamicBoolean
    enabled?: DynamicBoolean
    /** Label text (required by genui A2UI protocol). Parsed for protocol compliance;
     * ToggleButton is a switch without built-in text rendering. */
    label?: string
    styles?: jsonx.JsonElement
    onChange?: EventHandlerChain
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedToggleOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedToggleOptions()
        options.id = base.id; options.rawJson = jsonElement
        const isOnElem = jsonElement.tryGetElement("isOn")
        if (isOnElem !== undefined) options.isOn = DynamicParser.parseDynamicBoolean(isOnElem)
        const enabledElem = jsonElement.tryGetElement("enabled")
        if (enabledElem !== undefined) options.enabled = DynamicParser.parseDynamicBoolean(enabledElem)
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem !== undefined && labelElem.jsonType === jsonx.JsonType.JsonString) {
            options.label = labelElem.asString()
        }
        options.styles = parseStylesField(jsonElement)
        options.onChange = parseEventHandlers(jsonElement, "onChange")
        return options
    }

}

@memo

export function ExtendedToggle(options: ExtendedToggleOptions): void {

    let resolver = currentDynamicValueResolver()
    let surfaceState = currentSurfaceState()
    const isOnVal = options.isOn
    const enabledVal = options.enabled
    // Resolve enabled: default true per spec
    const isEnabled = enabledVal !== undefined ? (resolver.resolveDynamicValueNonMemo(enabledVal, DynamicType.BooleanType) ?? true) : true
    // Use resolveDynamicValueNonMemo to avoid creating MutableState during render.
    const isOnInitial = isOnVal !== undefined
        ? resolver.resolveDynamicValueNonMemo(isOnVal, DynamicType.BooleanType) : undefined
    const initial = (isOnInitial instanceof boolean ? isOnInitial : false)
    // Local reactive state so the toggle visually flips on click even when isOn is a
    // literal (no DataBinding to write back to). The .value is read into a top-level
    // local (classic reactive capture) so this memo re-runs on every change.
    const checkedState = rememberMutableState<boolean>(initial)
    // Write isOn to data model so getToggleValue(id) can read it.
    // Only write in event handlers, never during render, to avoid re-render loops.
    const togglePath = remember(() => new DataBinding("/@component/" + options.id + "/isOn"))
    const styles = options.styles
    // Cache color parsing — styles are static across the toggle's lifetime.
    const selectedColor = remember(() =>
        styles !== undefined ? getHexColor(styles, "selectedColor") : undefined)
    const unselectedColor = remember(() =>
        styles !== undefined ? getHexColor(styles, "unSelectedColor") : undefined)
    const switchPointColor = remember(() =>
        styles !== undefined ? getHexColor(styles, "switchPointColor") : undefined)

    Component({ sizePolicy: SizePolicy.Wrapped }) {
        if (styles !== undefined) applyStylesFromJson(styles, false)
            
        ToggleButton(checkedState.value, {
            color: selectedColor,
            uncheckedColor: unselectedColor,
            markerColor: switchPointColor,
            onClick: (_event: PointerEvent): void => {
                // @SuppressWarnings("implicit-truthiness")
                if (!isEnabled) return  // spec: enabled=false disables interaction
                const newVal = !checkedState.value
                checkedState.value = newVal
                resolver.updateDynamicBoolean(togglePath, newVal)
                if (isOnVal !== undefined) resolver.updateDynamicBoolean(isOnVal, newVal)
                if (options.onChange !== undefined) options.onChange!.wire(resolver, surfaceState)()
            }
        })
    }

}

// ═══════════════════════════════════════════════════════════════

// Progress — visual bar using Container with percentage-based fill

// ═══════════════════════════════════════════════════════════════

export class ExtendedProgressOptions extends ComponentCommonOptions {

    value?: number; total?: number; type?: string; styles?: jsonx.JsonElement
    /** Fill color parsed from styles.color  */
    fillColor?: Color
    /** Track background width in px */
    trackWidth: int = 200
    /** Default track height in dp when styles.height is absent (matches framework ProgressBar). */
    barHeight: int = 4
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedProgressOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedProgressOptions()
        options.id = base.id; options.rawJson = jsonElement
        const vElem = jsonElement.tryGetElement("value")
        if (vElem !== undefined && vElem.jsonType === jsonx.JsonType.JsonNumber) options.value = vElem.asDouble()
        const tElem = jsonElement.tryGetElement("total")
        if (tElem !== undefined && tElem.jsonType === jsonx.JsonType.JsonNumber) options.total = tElem.asDouble()
        options.styles = parseStylesField(jsonElement)
        // Extract type/color from styles (the catalog contract puts both under styles).
        const stylesObj = options.styles
        if (stylesObj !== undefined && stylesObj.jsonType === jsonx.JsonType.JsonObject) {
            if (options.type === undefined) {
                const st = stylesObj.tryGetString("type")
                if (st != "") options.type = st
            }
            const colorStr = stylesObj.tryGetString("color")
            if (colorStr != "") options.fillColor = parseHexColor(colorStr)
        }
        // Parse width/height from styles for sizing (defaults).
        if (stylesObj !== undefined) {
            const wElem = stylesObj.tryGetElement("width")
            if (wElem !== undefined && wElem.jsonType === jsonx.JsonType.JsonNumber) options.trackWidth = wElem.asDouble().toInt()
            const hElem = stylesObj.tryGetElement("height")
            if (hElem !== undefined && hElem.jsonType === jsonx.JsonType.JsonNumber) options.barHeight = hElem.asDouble().toInt()
        }
        return options
    }

}

@memo
export function ExtendedProgress(options: ExtendedProgressOptions): void {

    const val = options.value ?? 0
    const total = options.total ?? 100
    const raw = total > 0 ? (val / total * 100) : 0.0
    const pct = raw > 100 ? 100.0 : (raw < 0 ? 0.0 : raw)
    const pctInt = pct.toInt()
    const pctStr = pctInt.toString() + "%"
    const ptype = options.type ?? "linear"
    const fillColor = options.fillColor ?? AmbientTheme().colors.base.primary

    // Apply standard styles — handles width, height, backgroundColor (track color).
    Component({}) {
        if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)

        if (ptype === "circular" || ptype === "ring") {
            // Circular/ring: show percentage text centered in a square.
            UseStyle({ sizePolicy: SizePolicy.Wrapped })
            Container({ width: options.trackWidth, height: options.trackWidth, backgroundColor: Color.LightGray }) {
                ArkText(pctStr, { fontSize: 14 }) {}
            }
        } else {
            // Linear bar: the outer track already gets its width/height from
            // applyStylesFromJson (e.g. width:"86%", height:"14%"). Draw the fill as a
            // percentage of the track width and spanning the full track height. Fall back
            // to a fixed barHeight only when styles does not specify a height.
            const styles = options.styles
            const stylesObj = styles !== undefined && styles.jsonType === jsonx.JsonType.JsonObject ? styles : undefined
            // Default track background so the full track is visible behind the fill
            // (matches framework ProgressBar trackColor) when the case doesn't set one.
            if (stylesObj === undefined || stylesObj.tryGetElement("backgroundColor") === undefined) {
                UseStyle({ backgroundColor: Color.rgb(230, 230, 234) })
            }
            const hasHeight = stylesObj !== undefined && stylesObj.tryGetElement("height") !== undefined
            if (hasHeight) {
                Container({ widthSpec: pctStr, heightPolicy: SizePolicy.Stretched, backgroundColor: fillColor }) {}
            } else {
                Container({ widthSpec: pctStr, height: options.barHeight, backgroundColor: fillColor }) {}
            }
        }
    }

}

// ═══════════════════════════════════════════════════════════════

// Radio — uses ArkRadioButton with group selection

// ═══════════════════════════════════════════════════════════════

export class ExtendedRadioOptions extends ComponentCommonOptions {

    value?: string; checked?: boolean; group?: string; styles?: jsonx.JsonElement; onChange?: EventHandlerChain
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedRadioOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedRadioOptions()
        options.id = base.id; options.rawJson = jsonElement
        const vElem = jsonElement.tryGetElement("value")
        if (vElem !== undefined && vElem.jsonType === jsonx.JsonType.JsonString) options.value = vElem.asString()
        const cElem = jsonElement.tryGetElement("checked")
        if (cElem !== undefined) { if (cElem.jsonType === jsonx.JsonType.JsonTrue) options.checked = true; else if (cElem.jsonType === jsonx.JsonType.JsonFalse) options.checked = false }
        const gElem = jsonElement.tryGetElement("group")
        if (gElem !== undefined && gElem.jsonType === jsonx.JsonType.JsonString) options.group = gElem.asString()
        options.styles = parseStylesField(jsonElement)
        options.onChange = parseEventHandlers(jsonElement, "onChange")
        return options
    }

}

@memo

export function ExtendedRadio(options: ExtendedRadioOptions): void {

    let resolver = currentDynamicValueResolver()
    let surfaceState = currentSurfaceState()
    const group = options.group ?? ""
    const value = options.value ?? ""
    const initialChecked = options.checked ?? false
    // Shared reactive selection per group (housed on SurfaceState so it's cleaned up on
    // dispose). All radios in a group share one MutableState — clicking one deselects
    // the others. Falls back to a per-id slot when no group is given.
    const groupKey = group.length > 0 ? group : options.id
    const selState = surfaceState.getRadioGroupSelection(groupKey, initialChecked ? value : "")
    // Write selected value to data model so getRadioValue(group) can read it.
    // Only write in event handlers — initial default ("no selection") is handled
    // by the read function returning "" when no data model entry exists.
    // Classic reactive capture: read selState.value into a top-level local and pass it
    // as a direct argument (not captured in a lambda), so this memo re-runs on change.
    const isChecked = selState.value === value
    ArkRadioButton(isChecked, {
        text: value,
        onClick: (_event: PointerEvent): void => {
            selState.value = value
            resolver.updateDynamicString(new DataBinding("/@component/radio/" + group), value)
            if (options.onChange !== undefined) options.onChange!.wire(resolver, surfaceState)()
        }
    } as CheckedButtonStyle) {
        UseStyle({ sizePolicy: SizePolicy.Wrapped })
        if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
    }

}

// ═══════════════════════════════════════════════════════════════

// Checkbox — uses ArkCheckBox with label, group, and value tracking

// ═══════════════════════════════════════════════════════════════

export class ExtendedCheckboxOptions extends ComponentCommonOptions {

    label?: DynamicString; group?: DynamicString; select?: DynamicBoolean; value?: DynamicString
    styles?: jsonx.JsonElement; onChange?: EventHandlerChain
    onClick?: EventHandlerChain
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedCheckboxOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedCheckboxOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const lElem = jsonElement.tryGetElement("label")
        if (lElem !== undefined) options.label = DynamicParser.parseDynamicString(lElem)
        const gElem = jsonElement.tryGetElement("group")
        if (gElem !== undefined) options.group = DynamicParser.parseDynamicString(gElem)
        const sElem = jsonElement.tryGetElement("select")
        if (sElem !== undefined) options.select = DynamicParser.parseDynamicBoolean(sElem)
        const vElem = jsonElement.tryGetElement("value")
        if (vElem !== undefined) options.value = DynamicParser.parseDynamicString(vElem)
        options.styles = parseStylesField(jsonElement)
        options.onChange = parseEventHandlers(jsonElement, "onChange")
        options.onClick = parseEventHandlers(jsonElement, "onClick")
        return options
    }

}

@memo
export function ExtendedCheckbox(options: ExtendedCheckboxOptions): void {

    let resolver = currentDynamicValueResolver()
    let surfaceState = currentSurfaceState()
    const selVal = options.select
    // Use resolveDynamicValueNonMemo to avoid creating MutableState during render
    // (prohibited: "modify a state when updating a call tree").
    // The checkbox owns its checked state via rememberMutableState — the binding
    // is only used for write-back on click, not for external reactive reads.
    const selInitial = selVal !== undefined
        ? resolver.resolveDynamicValueNonMemo(selVal, DynamicType.BooleanType) : undefined
    const initial = (selInitial instanceof boolean ? selInitial : false)
    // Local reactive state so the checkbox toggles on click even with no `select` binding.
    const checkedState = rememberMutableState<boolean>(initial)
    // Resolve group (supports dynamic values)
    let group = ""
    const grp = options.group
    if (grp !== undefined) {
        group = resolver.resolveDynamicString(grp) ?? ""
    }
    // Resolve label (supports dynamic values)
    let labelText = ""
    const lbl = options.label
    if (lbl !== undefined) {
        labelText = resolver.resolveDynamicString(lbl) ?? ""
    }
    // Resolve value (supports dynamic values) - used in click handler
    // @SuppressWarnings("implicit-truthiness")
    const valueText: string = (options.value ? resolver.resolveDynamicString(options.value!) : undefined) ?? options.id
    // Read shape from styles per schema: Checkbox.shape ∈ {circle, rounded_square}.
    // Default to circle per spec.   
    let cbShape: CheckBoxShape = CheckBoxShape.CIRCLE  // spec default
    if (options.styles !== undefined) {
        const shapeElem = options.styles!.tryGetElement("shape")
        if (shapeElem !== undefined && shapeElem.jsonType === jsonx.JsonType.JsonString) {
            const s = shapeElem.asString()
            if (s === "circle") cbShape = CheckBoxShape.CIRCLE
            if (s === "rounded_square") cbShape = CheckBoxShape.ROUNDED_SQUARE
        }
    }

    // Parse selectedColor, unselectedColor, and borderRadius from styles
    let selectedColor: Color | undefined = undefined
    let unselectedColor: Color | undefined = undefined
    let borderRadius: RoundedCorners | undefined = undefined
    if (options.styles !== undefined) {
        const scElem = options.styles!.tryGetElement("selectedColor")
        if (scElem !== undefined && scElem.jsonType === jsonx.JsonType.JsonString) {
            selectedColor = parseHexColor(scElem.asString())
        }
        const ucElem = options.styles!.tryGetElement("unselectedColor")
        if (ucElem !== undefined && ucElem.jsonType === jsonx.JsonType.JsonString) {
            unselectedColor = parseHexColor(ucElem.asString())
        }
        // Parse borderRadius
        const brElem = options.styles!.tryGetElement("borderRadius")
        if (brElem !== undefined) {
            if (brElem.jsonType === jsonx.JsonType.JsonNumber) {
                const val = brElem.asDouble()
                if (val >= 0) borderRadius = RoundedCorners.dp(val)
            } else if (brElem.jsonType === jsonx.JsonType.JsonObject) {
                // Per-corner radius: { topLeft, topRight, bottomRight, bottomLeft }
                const tl = tryGetNumber(brElem, "topLeft")
                const tr = tryGetNumber(brElem, "topRight")
                const brVal = tryGetNumber(brElem, "bottomRight")
                const bl = tryGetNumber(brElem, "bottomLeft")
                if (tl !== undefined || tr !== undefined || brVal !== undefined || bl !== undefined) {
                    borderRadius = RoundedCorners.dp(
                        tl ?? 0,
                        tr ?? 0,
                        brVal ?? 0,
                        bl ?? 0
                    )
                }
            }
        }
    }

    // Classic reactive capture: read checkedState.value into a top-level local and pass
    // it as a direct argument so this memo re-runs on every toggle.
    const isChecked = checkedState.value
    ArkCheckBox(isChecked, {
        text: labelText,
        buttonChecked: selectedColor,
        buttonUnchecked: unselectedColor,
        corners: borderRadius,
        onClick: (event: PointerEvent): void => {
            const newVal = !checkedState.value
            checkedState.value = newVal
            // Update the checkbox group in the data model.
            if (group.length > 0) {
                const path = new DataBinding("/@component/checkbox/" + group)
                const val = resolver.resolveDynamicValueNonMemo(path, DynamicType.StringListType)
                let members: string[] = DynamicTypeChecker.asStringArray(val as DynamicValue) ?? []
                members = members.slice(0)
                const idx = members.indexOf(valueText)
                if (newVal && idx < 0) members.push(valueText)
                if (!newVal && idx >= 0) members.splice(idx, 1)
                resolver.updateDynamicStringList(path, members)
            }
            if (selVal !== undefined) resolver.updateDynamicBoolean(selVal, newVal)
            // Trigger the CheckboxGroup's onChange handler if registered
            if (group.length > 0) {
                surfaceState.triggerCheckboxGroupHandler(group)
            }
            // Wire onChange with eventData { value: boolean }
            if (options.onChange !== undefined) {
                const ctx: EventContext = { componentId: options.id, eventData: new Map<string, DynamicPrimitiveValue>() }
                ctx.eventData!.set("value", newVal)
                options.onChange!.wire(resolver, surfaceState, ctx)()
            }
            // Wire onClick with eventData { x: number, y: number }
            if (options.onClick !== undefined) {
                const ctx: EventContext = { componentId: options.id, eventData: new Map<string, DynamicPrimitiveValue>() }
                ctx.eventData!.set("x", event.x)
                ctx.eventData!.set("y", event.y)
                options.onClick!.wire(resolver, surfaceState, ctx)()
            }
        }
    } as CheckedButtonStyle, cbShape) {
        UseStyle({ sizePolicy: SizePolicy.Wrapped })
        if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
    }

}

// Helper to get a number from a JSON element
function tryGetNumber(obj: jsonx.JsonElement, key: string): number | undefined {
    const e = obj.tryGetElement(key)
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonNumber) {
        const val = e.asDouble()
        if (val >= 0) return val
    }
    return undefined
}

// ═══════════════════════════════════════════════════════════════

// CheckboxGroup — select-all checkbox for grouped checkboxes

// ═══════════════════════════════════════════════════════════════

export class ExtendedCheckboxGroupOptions extends ComponentCommonOptions {

    group?: DynamicString; selectAll?: DynamicBoolean
    styles?: jsonx.JsonElement; onChange?: EventHandlerChain
    onClick?: EventHandlerChain
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedCheckboxGroupOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedCheckboxGroupOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const gElem = jsonElement.tryGetElement("group")
        if (gElem !== undefined) options.group = DynamicParser.parseDynamicString(gElem)
        const saElem = jsonElement.tryGetElement("selectAll")
        if (saElem !== undefined) options.selectAll = DynamicParser.parseDynamicBoolean(saElem)
        options.styles = parseStylesField(jsonElement)
        options.onChange = parseEventHandlers(jsonElement, "onChange")
        options.onClick = parseEventHandlers(jsonElement, "onClick")
        return options
    }

}

@memo
export function ExtendedCheckboxGroup(options: ExtendedCheckboxGroupOptions, @memo content?: () => void): void {
    let resolver = currentDynamicValueResolver()
    let surfaceState = currentSurfaceState()
    // Resolve group (supports dynamic values)
    let group = ""
    const grp = options.group
    if (grp !== undefined) {
        group = resolver.resolveDynamicString(grp) ?? ""
    }
    // Register onChange handler so individual checkboxes can trigger it
    const onChange = options.onChange
    if (onChange !== undefined && group.length > 0) {
        surfaceState.registerCheckboxGroupHandler(group, onChange)
    }
    const selAllVal = options.selectAll
    // Resolve selectAll initial value (supports dynamic)
    const selAllInitial = selAllVal !== undefined
        ? resolver.resolveDynamicValueNonMemo(selAllVal, DynamicType.BooleanType) : undefined
    const initialSelAll = (selAllInitial instanceof boolean ? selAllInitial : false)
    // Local reactive state for the group checkbox
    const groupCheckedState = rememberMutableState<boolean>(initialSelAll)

    // Read checkboxShape from styles (default: circle per spec)
    let cbShape: CheckBoxShape = CheckBoxShape.CIRCLE  // spec default
    if (options.styles !== undefined) {
        const shapeElem = options.styles!.tryGetElement("checkboxShape")
        if (shapeElem !== undefined && shapeElem.jsonType === jsonx.JsonType.JsonString) {
            const s = shapeElem.asString()
            if (s === "circle") cbShape = CheckBoxShape.CIRCLE
            if (s === "rounded_square") cbShape = CheckBoxShape.ROUNDED_SQUARE
        }
    }

    // Parse selectedColor, unSelectedColor from styles
    let selectedColor: Color | undefined = undefined
    let unselectedColor: Color | undefined = undefined
    if (options.styles !== undefined) {
        const scElem = options.styles!.tryGetElement("selectedColor")
        if (scElem !== undefined && scElem.jsonType === jsonx.JsonType.JsonString) {
            selectedColor = parseHexColor(scElem.asString())
        }
        const ucElem = options.styles!.tryGetElement("unSelectedColor")
        if (ucElem !== undefined && ucElem.jsonType === jsonx.JsonType.JsonString) {
            unselectedColor = parseHexColor(ucElem.asString())
        }
    }

    // Classic reactive capture
    const isChecked = groupCheckedState.value

    // Container to hold the group checkbox and content
    ArkColumn({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 8,
    }) {
        // Group select-all checkbox (rendered as a checkbox, not a button)
        ArkCheckBox(isChecked, {
            text: "",
            buttonChecked: selectedColor,
            buttonUnchecked: unselectedColor,
            onClick: (_event: PointerEvent): void => {
                const newVal = !groupCheckedState.value
                groupCheckedState.value = newVal
                // Update all checkboxes in the group via data model
                if (group.length > 0) {
                    const path = new DataBinding("/@component/checkbox/" + group)
                    // When selecting all, we don't know which checkboxes exist yet
                    // The spec says selectAll controls the group, but individual checkboxes
                    // can override with their own select property.
                    // We store the selectAll state in the data model for individual checkboxes to read.
                    resolver.updateDynamicBoolean(new DataBinding(path + "/selectAll"), newVal)
                }
                if (selAllVal !== undefined) resolver.updateDynamicBoolean(selAllVal, newVal)
                // Wire onChange with eventData { value: string[], status: string }
                if (options.onChange !== undefined) {
                    const ctx: EventContext = { componentId: options.id, eventData: new Map<string, DynamicPrimitiveValue>() }
                    // Get current selected values
                    const values: string[] = []
                    if (newVal) {
                        // When selecting all, we emit an empty array since we don't know the values yet
                        // The actual values will be determined by individual checkboxes
                        ctx.eventData!.set("value", values)
                        ctx.eventData!.set("status", newVal ? "All" : "None")
                    } else {
                        ctx.eventData!.set("value", values)
                        ctx.eventData!.set("status", "None")
                    }
                    options.onChange!.wire(resolver, surfaceState, ctx)()
                }
                // Wire onClick with eventData { x: number, y: number }
                if (options.onClick !== undefined) {
                    const ctx: EventContext = { componentId: options.id, eventData: new Map<string, DynamicPrimitiveValue>() }
                    ctx.eventData!.set("x", _event.x)
                    ctx.eventData!.set("y", _event.y)
                    options.onClick!.wire(resolver, surfaceState, ctx)()
                }
            }
        } as CheckedButtonStyle, cbShape) {
            UseStyle({ sizePolicy: SizePolicy.Wrapped })
            if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
        }

        // Render children content (the actual checkboxes)
        content?.()
    }

}

// ═══════════════════════════════════════════════════════════════

// Select — uses ArkUI ComboBox

// ═══════════════════════════════════════════════════════════════

export class ExtendedSelectOptions extends ComponentCommonOptions {

    optionsList?: string[]; value?: string; selected?: DynamicNumber; styles?: jsonx.JsonElement
    onSelect?: EventHandlerChain
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedSelectOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedSelectOptions()
        options.id = base.id; options.rawJson = jsonElement
        const optsElem = jsonElement.tryGetElement("options")
        if (optsElem !== undefined && optsElem.jsonType === jsonx.JsonType.JsonArray) options.optionsList = parseStringArray(optsElem.asArray())
        const vElem = jsonElement.tryGetElement("value")
        if (vElem !== undefined && vElem.jsonType === jsonx.JsonType.JsonString) options.value = vElem.asString()
        const selElem = jsonElement.tryGetElement("selected")
        if (selElem !== undefined) options.selected = DynamicParser.parseDynamicNumber(selElem)
        options.styles = parseStylesField(jsonElement)
        options.onSelect = parseEventHandlers(jsonElement, "onSelect")
        return options
    }

}

@memo

export function ExtendedSelect(options: ExtendedSelectOptions): void {
    let resolver = currentDynamicValueResolver()
    let surfaceState = currentSurfaceState()
    const optionsList: string[] = options.optionsList ?? []
    // Resolve the selected index (default 0); clamp into the options range.
    const selIdx = options.selected !== undefined
        ? (resolver.resolveDynamicNumber(options.selected as DynamicNumber) ?? 0).toInt()
        : 0
    const initial = selIdx >= 0 && selIdx < optionsList.length ? selIdx : 0
    const state = rememberComboBoxState(false, initial)

    // Label for one item. A case may ship a Select with `value` but no
    // `options` array (42-app-extended-showcase): the ComboBox still asks for
    // the selected item at index 0, and indexing an empty list is a RangeError
    // that takes the whole render loop down. Show `value` instead.
    const labelAt = (item: int): string => {
        if (item >= 0 && item < optionsList.length) return optionsList[item]
        return options.value ?? ""
    }

    ComboBox(state, optionsList.length, undefined, (item: int, isSelected: boolean): void => {
        Container({ sizePolicy: SizePolicy.Wrapped }) {
            if (isSelected) {
                ArkText(labelAt(item), { oneline: true })
            } else {
                ArkText(labelAt(item), { oneline: true })
                OnClick((): void => {
                    state.expanded = false
                    state.selectedItem = item
                    if (options.selected !== undefined) {
                        resolver.updateDynamicNumber(options.selected as DynamicNumber, item)
                    }
                    if (options.onSelect !== undefined) {
                        const ctx: EventContext = { componentId: options.id, eventData: new Map<string, DynamicPrimitiveValue>() }
                        ctx.eventData!.set("index", item)
                        ctx.eventData!.set("value", optionsList[item])
                        options.onSelect!.wire(resolver, surfaceState, ctx)()
                    }
                })
            }
        }
    })
}

// ═══════════════════════════════════════════════════════════════

// Stack — z-order overlay layout (passthrough container)

// ═══════════════════════════════════════════════════════════════

export class ExtendedStackOptions extends ComponentCommonOptions {
    styles?: jsonx.JsonElement
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedStackOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedStackOptions()
        options.id = base.id; options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)
        return options
    }

}

@memo
export function ExtendedStack(options: ExtendedStackOptions, @memo content?: () => void): void {
    Container({}) {
        if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
        content?.()
    }
}

// ═══════════════════════════════════════════════════════════════

// Grid — grid layout (passthrough container)

// ═══════════════════════════════════════════════════════════════

export class ExtendedGridOptions extends ComponentCommonOptions {

    styles?: jsonx.JsonElement
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedGridOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedGridOptions()
        options.id = base.id; options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)
        return options
    }

}

@memo

export function ExtendedGrid(options: ExtendedGridOptions, @memo content?: () => void): void {
    // TODO: Implement me
    //if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
    content?.()

}

// ═══════════════════════════════════════════════════════════════

// Divider (extended) — styled horizontal/vertical line

// ═══════════════════════════════════════════════════════════════

export class ExtendedDividerOptions extends ComponentCommonOptions {
    styles?: jsonx.JsonElement;
    strokeWidth?: number;
    vertical?: boolean;
    color?: string;

    constructor() { super() }

    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedDividerOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedDividerOptions()
        options.id = base.id; options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)
        // Parse strokeWidth, vertical, and color from inside styles.
        if (options.styles !== undefined) {
            const swInStyles = options.styles!.tryGetElement("strokeWidth")
            if (swInStyles !== undefined) {
                if (swInStyles.jsonType === jsonx.JsonType.JsonNumber) {
                    options.strokeWidth = swInStyles.asDouble()
                } else if (swInStyles.jsonType === jsonx.JsonType.JsonString) {
                    const n = Number.parseFloat(swInStyles.asString().trim())
                    if (!Number.isNaN(n) && n > 0) options.strokeWidth = n
                }
            }
        }
        if (options.styles !== undefined) {
            const vInStyles = options.styles!.tryGetElement("vertical")
            if (vInStyles !== undefined) { if (vInStyles.jsonType === jsonx.JsonType.JsonTrue) options.vertical = true; else if (vInStyles.jsonType === jsonx.JsonType.JsonFalse) options.vertical = false }
        }
        if (options.styles !== undefined) {
            const cInStyles = options.styles!.tryGetElement("color")
            if (cInStyles !== undefined && cInStyles.jsonType === jsonx.JsonType.JsonString) options.color = cInStyles.asString()
        }
        return options
    }
}

@memo
export function ExtendedDivider(options: ExtendedDividerOptions): void {
    const isVertical = options.vertical ?? false
    const sw = Math.max(1, options.strokeWidth ?? 1)
    // Parse color from options (defaults to theme-based gray if not specified)
    const colorStr = options.color
    const bgColor = colorStr !== undefined && colorStr.length > 0 ? (parseHexColor(colorStr) ?? AmbientTheme().colors.foreground.level3) : AmbientTheme().colors.foreground.level3
    Component({}) {
        UseStyle({ backgroundColor: bgColor })
        // Apply divider-specific dimensions based on orientation.
        if (isVertical) {
            UseStyle({ width: sw })
        } else {
            UseStyle({ height: sw })
        }
    }
}

// ═══════════════════════════════════════════════════════════════

// Tabs + TabContent (extended) — uses ArkUI SwipeController + Swipe

// for content animation and RepeatByArray for tab headers.

// ═══════════════════════════════════════════════════════════════

export class ExtendedTabsOptions extends ComponentCommonOptions {

    barPosition?: string; tabIndex?: DynamicNumber; scrollable?: boolean; vertical?: boolean; styles?: jsonx.JsonElement; onChange?: EventHandlerChain; children: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedTabsOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedTabsOptions()
        options.id = base.id; options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)
        const tiElem = jsonElement.tryGetElement("tabIndex")
        if (tiElem !== undefined) options.tabIndex = DynamicParser.parseDynamicNumber(tiElem)
        const scElem = jsonElement.tryGetElement("scrollable")
        if (scElem !== undefined) { if (scElem.jsonType === jsonx.JsonType.JsonTrue) options.scrollable = true; else if (scElem.jsonType === jsonx.JsonType.JsonFalse) options.scrollable = false }
        const vElem = jsonElement.tryGetElement("vertical")
        if (vElem !== undefined) { if (vElem.jsonType === jsonx.JsonType.JsonTrue) options.vertical = true; else if (vElem.jsonType === jsonx.JsonType.JsonFalse) options.vertical = false }
        const chElem = jsonElement.tryGetElement("children")
        if (chElem !== undefined && chElem.jsonType === jsonx.JsonType.JsonArray) {
            options.children = parseStringArray(chElem.asArray())
        }
        options.onChange = parseEventHandlers(jsonElement, "onChange")
        return options
    }

}

/**
 * Render a single tab header from an encoded composite key.
 * The key packs childId + "\x00" + title + "\x00" + iconSvg so that
 * memoBind produces a fresh identity when any of those change.
 */
@memo
function renderTabHeader(key: string): void {
    const sep1 = key.indexOf("\x00")
    const sep2 = sep1 >= 0 ? key.indexOf("\x00", sep1 + 1) : -1
    const title = sep2 > sep1 ? key.substring(sep1 + 1, sep2) : (sep1 >= 0 ? "Tab" : key)
    const iconSvg = sep2 >= 0 ? key.substring(sep2 + 1) : ""
    Container(ThemeStyle("Tabs", "Header"), () => {
        // Read selection INSIDE the builder (like the framework's BasicTabHeader) so the
        // builder memo re-runs when the controller's selectedIndex changes. Reading it at
        // the top level captured a stale boolean: renderTabHeader's re-run reuses this
        // builder's callsite, so the captured value never refreshed and the indicator
        // stayed pinned to the first tab.
        const selected = CurrentTabSelected()
        UseStyle({ widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })
        OnClick(CurrentTabSelectOnClick())
        if (iconSvg.length > 0) {
            ImageByPathSVG(iconSvg, {
                width: 16, height: 16, overlay: true,
                foreground: selected ? AmbientTheme().colors.foreground.level1 : AmbientTheme().colors.foreground.level2,
            })
        }
        ArkText(title, {
            fontSize: 13,
            fontStyle: selected ? FontStyle.BOLD : FontStyle.NORMAL,
        })
    })
}

/**
 * Bottom-bar tab layout: content on top, headers at the bottom.
 * Uses Swipe directly since BasicFlowTabs always places headers first.
 */
@memo
function renderTabsBottomBar(controller: TabController, style?: ScrollableFlowStyle): void {
    contextLocalScope("ohos.koala.tab.controller", controller) {
        ArkColumn({
            contentAlignment: Alignment.CenterTop,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                Swipe<TabDescriptor>(controller, (tab: TabDescriptor, current: boolean): void => {
                    if (current) tab.content?.()
                })
            }
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                backgroundColor: style?.backgroundColor ?? Color.gray(220),
                padding: style?.padding ?? indents(6),
            }) {
                Flow({
                    contentGap: style?.contentGap ?? 4,
                }) {
                    RepeatByArray<TabDescriptor>(controller.views,
                        (v: TabDescriptor, _: int): int => Runtime.getHashCodeByValue(v).toInt(),
                        (tab: TabDescriptor, idx: int): void => {
                            contextLocalScope("ohos.koala.tab.index", idx, tab.header)
                        })
                }
            }
        }
    }
}

@memo
function extEmptyHeader(_key: string): void { }

// Header bar. currentIndex.value is read INLINE (not captured in a local) so every
// header re-renders when the selection changes — this is what keeps the active
// indicator in sync, and it sidesteps the memoBind/CurrentTabSelected chain.
@memo
function extTabHeaderBar(
    childIds: string[], titles: string[], iconSvgs: string[],
    currentIndex: MutableState<int>, onClick: (i: int) => void
): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: Color.gray(220),
        padding: indents(6),
    }) {
        Flow({ contentGap: 4 }) {
            RepeatByArray<string>(
                childIds,
                (_id: string, idx: int): int => idx,
                (_id: string, idx: int): void => {
                    Container(ThemeStyle("Tabs", "Header")) {
                        UseStyle({ widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })
                        OnClick((): void => { onClick(idx) })
                        if (iconSvgs[idx].length > 0) {
                            ImageByPathSVG(iconSvgs[idx], {
                                width: 16, height: 16, overlay: true,
                                foreground: currentIndex.value === idx ? Color.Black : Color.DarkGray,
                            })
                        }
                        ArkText(titles[idx], {
                            fontSize: 13,
                            fontStyle: currentIndex.value === idx ? FontStyle.BOLD : FontStyle.NORMAL,
                        })
                    }
                }
            )
        }
    }
}

// Content area: Swipe animates between tabs based on the controller's selection.
@memo
function extTabContent(controller: TabController): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Swipe<TabDescriptor>(controller, (tab: TabDescriptor, current: boolean): void => {
            if (current) tab.content?.()
        })
    }
}

@memo
export function ExtendedTabs(options: ExtendedTabsOptions, @memo content?: () => void): void {
    const childIds = options.children
    const count = childIds.length
    if (count === 0) { content?.(); return }
    Component({}) {
        if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
    const surfaceState = currentSurfaceState()
    const resolver = currentDynamicValueResolver()
    // Resolve initial tab index: restored state > dynamic tabIndex > 0
    const savedIndex = surfaceState.getTabIndex(options.id)
    let initialIndex = 0
    if (savedIndex !== undefined) {
        initialIndex = savedIndex
    } else if (options.tabIndex !== undefined) {
        const idx = resolver.resolveDynamicNumber(options.tabIndex!)
        if (idx !== undefined && idx >= 0 && idx.toInt() < count) initialIndex = idx.toInt()
    }
    if (initialIndex >= count) initialIndex = 0
    // currentIndex drives the header indicator (read inline in extTabHeaderBar).
    // The TabController drives Swipe content animation; the two are kept in sync via
    // onSelect (swipe → index) and onHeaderClick (click → controller.select + index).
    const currentIndex = rememberMutableState<int>(initialIndex)
    // Read titles and icons from child ExtendedTabContent components stored in surface state
    const titles: string[] = []
    const iconSvgs: string[] = []
    for (let i = 0; i < count; i++) {
        const def = surfaceState.getById(childIds[i])
        let title = "Tab " + (i + 1)
        let iconSvg = ""
        if (def !== undefined) {
            const opts = def.props as ExtendedTabContentOptions
            if (opts.title !== undefined && (opts.title as string).length > 0) title = opts.title as string
            if (opts.icon !== undefined && (opts.icon as string).length > 0) {
                const iconName = parseIconName(opts.icon as string)
                if (iconName !== undefined) iconSvg = getIconSvgPath(iconName)
            }
        }
        titles.push(title)
        iconSvgs.push(iconSvg)
    }
    // Swipe content descriptors. header is a no-op (headers are rendered by extTabHeaderBar).
    const descriptors: TabDescriptor[] = []
    for (let i = 0; i < count; i++) {
        descriptors.push({
            header: memoBind(extEmptyHeader, childIds[i]),
            content: memoBind(renderChild, childIds[i]),
        })
    }
    const controller = remember(() => new TabController(descriptors, {
        initialIndex: initialIndex,
        slide: options.vertical === true ? Orientation.Vertical : Orientation.Horizontal,
        onSelect: (idx: int): void => {
            currentIndex.value = idx
            surfaceState.setTabIndex(options.id, idx)
            if (options.onChange !== undefined) options.onChange!.wire(resolver, surfaceState)()
        },
    }))
    const onHeaderClick = (i: int): void => {
        currentIndex.value = i
        controller.select(i)
        surfaceState.setTabIndex(options.id, i)
        if (options.onChange !== undefined) options.onChange!.wire(resolver, surfaceState)()
    }
    // Base style for the (now empty) framework header bar — the real headers are extTabHeaderBar.
    const baseStyle: ScrollableFlowStyle = {
        contentGap: 4,
        backgroundColor: Color.gray(220),
        padding: indents(6),
    }
    // Content is rendered through BasicFlowTabs/ScrollableBasicFlowTabs (the framework's
    // Swipe-based content switching, which is known to render), with no-op descriptor
    // headers so the framework header bar stays empty. The visible, reactive headers
    // come from extTabHeaderBar (inline currentIndex.value reads).
    ArkColumn({
        contentAlignment: Alignment.CenterTop,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        if (options.barPosition === "bottom") {
            if (options.scrollable === true) ScrollableBasicFlowTabs(controller, baseStyle)
            else BasicFlowTabs(controller, baseStyle)
            extTabHeaderBar(childIds, titles, iconSvgs, currentIndex, onHeaderClick)
        } else {
            extTabHeaderBar(childIds, titles, iconSvgs, currentIndex, onHeaderClick)
            if (options.scrollable === true) ScrollableBasicFlowTabs(controller, baseStyle)
            else BasicFlowTabs(controller, baseStyle)
        }
    }
    }
}

export class ExtendedTabContentOptions extends ComponentCommonOptions {

    title?: string; icon?: string; selectedSrc?: string; tabType?: string; styles?: jsonx.JsonElement
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedTabContentOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedTabContentOptions()
        options.id = base.id; options.rawJson = jsonElement
        const tElem = jsonElement.tryGetElement("title")
        if (tElem !== undefined && tElem.jsonType === jsonx.JsonType.JsonString) options.title = tElem.asString()
        const iElem = jsonElement.tryGetElement("icon")
        if (iElem !== undefined && iElem.jsonType === jsonx.JsonType.JsonString) options.icon = iElem.asString()
        const ssElem = jsonElement.tryGetElement("selectedSrc")
        if (ssElem !== undefined && ssElem.jsonType === jsonx.JsonType.JsonString) options.selectedSrc = ssElem.asString()
        const ttElem = jsonElement.tryGetElement("tabType")
        if (ttElem !== undefined && ttElem.jsonType === jsonx.JsonType.JsonString) options.tabType = ttElem.asString()
        options.styles = parseStylesField(jsonElement)
        return options
    }

}

@memo

export function ExtendedTabContent(options: ExtendedTabContentOptions, @memo content?: () => void): void {
    // TODO: Implement me
    // if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
    content?.()

}

// ═══════════════════════════════════════════════════════════════

// NavContainer — navigation container (passthrough)

// ═══════════════════════════════════════════════════════════════

export class ExtendedNavContainerOptions extends ComponentCommonOptions {

    styles?: jsonx.JsonElement; currentIndex?: DynamicNumber
    children: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedNavContainerOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedNavContainerOptions()
        options.id = base.id; options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)
        const ciElem = jsonElement.tryGetElement("currentIndex")
        if (ciElem !== undefined) options.currentIndex = DynamicParser.parseDynamicNumber(ciElem)
        const chElem = jsonElement.tryGetElement("children")
        if (chElem !== undefined && chElem.jsonType === jsonx.JsonType.JsonArray) options.children = parseStringArray(chElem.asArray())
        return options
    }

}

@memo

export function ExtendedNavContainer(options: ExtendedNavContainerOptions, @memo content?: () => void): void {
    // TODO: Implement me
    // if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
    content?.()

}

// ═══════════════════════════════════════════════════════════════

// Web — web view placeholder

// ═══════════════════════════════════════════════════════════════

export class ExtendedWebOptions extends ComponentCommonOptions {

    url?: string; styles?: jsonx.JsonElement
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedWebOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedWebOptions()
        options.id = base.id; options.rawJson = jsonElement
        const uElem = jsonElement.tryGetElement("url")
        if (uElem !== undefined && uElem.jsonType === jsonx.JsonType.JsonString) options.url = uElem.asString()
        options.styles = parseStylesField(jsonElement)
        return options
    }

}

@memo

export function ExtendedWeb(options: ExtendedWebOptions): void {
    // TODO: Implement me
    // if (options.styles !== undefined) applyStylesFromJson(options.styles!, false)
    ArkText("Web: " + (options.url ?? ""), {}) {}

}

// ═══════════════════════════════════════════════════════════════

// Helpers

// ═══════════════════════════════════════════════════════════════

function parseStringArray(arr: jsonx.JsonElement[]): string[] {

    const result: string[] = []
    for (let i = 0; i < arr.length; i++) {
        if (arr[i].jsonType === jsonx.JsonType.JsonString) result.push(arr[i].asString())
    }
    return result

}

/** Parse a number or "24fp" string into a number. */
function parseNum(obj: jsonx.JsonElement, key: string): number | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonNumber) return e.asDouble()
    if (e.jsonType === jsonx.JsonType.JsonString) {
        const n = Number.parseFloat(e.asString().trim())
        if (!Number.isNaN(n)) return n
    }
    return undefined
}

/** Parse fontScaleMode ("followSystem" | "custom") into a FontScaleMode. */
function parseFontScaleMode(obj: jsonx.JsonElement): FontScaleMode | undefined {
    const e = obj.tryGetElement("fontScaleMode")
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonString) return undefined
    switch (e.asString().trim().toLowerCase()) {
        case "custom": return FontScaleMode.Custom
        case "followsystem":
        case "follow_system":
        case "system": return FontScaleMode.FollowSystem
        default: return undefined
    }
}
