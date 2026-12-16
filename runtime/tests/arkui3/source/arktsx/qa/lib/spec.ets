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
 * Spec model — portable UI test specs as JSON.
 *
 * A spec names an app (registered factory or a2ui case payload, see
 * backend-headless), then drives it through interleaved action and
 * expectation steps over the qa session. Spec files are data: the same
 * file runs headless in CI, over grasp on a device, or from the CLI.
 *
 * Step shape: every entry in `steps` has EXACTLY ONE of `action` or
 * `expect`. Fields beyond the ones an action/expect reads are a parse
 * error, not silently ignored — a spec that lies about what it does is
 * worse than no spec.
 */

import { readFileSync } from "arktsx.io"
import { SelectorFilter, SelectorRect, parseSelector } from "arktsx.ui"
import { WaitState, parseWaitState } from "./wait"
import { hasKey, readInt, readString } from "./jsonx-utils"

// ---- Wire enums (sealed sets: numeric enum + string mappers) ----

export enum SpecSetupKind {
    EtsApp,
    A2uiCase,
}

export function specSetupKindToString(kind: SpecSetupKind): string {
    if (kind === SpecSetupKind.EtsApp) {
        return "ets-app"
    }
    return "a2ui-case"
}

export function parseSpecSetupKind(value: string): SpecSetupKind {
    if (value === "ets-app") {
        return SpecSetupKind.EtsApp
    }
    if (value === "a2ui-case") {
        return SpecSetupKind.A2uiCase
    }
    throw new Error(`unknown setup kind '${value}'`)
}

export enum SpecActionKind {
    Click,
    Type,
    Press,
    Scroll,
    Swipe,
    Wait,
}

export function specActionKindToString(kind: SpecActionKind): string {
    switch (kind) {
        case SpecActionKind.Click:
            return "click"
        case SpecActionKind.Type:
            return "type"
        case SpecActionKind.Press:
            return "press"
        case SpecActionKind.Scroll:
            return "scroll"
        case SpecActionKind.Swipe:
            return "swipe"
        case SpecActionKind.Wait:
            return "wait"
        default:
            return "unknown"
    }
}

export function parseSpecActionKind(value: string): SpecActionKind {
    if (value === "click") {
        return SpecActionKind.Click
    }
    if (value === "type") {
        return SpecActionKind.Type
    }
    if (value === "press") {
        return SpecActionKind.Press
    }
    if (value === "scroll") {
        return SpecActionKind.Scroll
    }
    if (value === "swipe") {
        return SpecActionKind.Swipe
    }
    if (value === "wait") {
        return SpecActionKind.Wait
    }
    throw new Error(`unknown action '${value}'`)
}

export enum SpecExpectKind {
    ToBeVisible,
    ToBeHidden,
    ToHaveText,
    ToContainText,
    ToHaveCount,
    ToHaveRole,
    ToBeEnabled,
    ToBeDisabled,
    ToHaveBounds,
    ToMatchGolden,
}

export function specExpectKindToString(kind: SpecExpectKind): string {
    switch (kind) {
        case SpecExpectKind.ToBeVisible:
            return "toBeVisible"
        case SpecExpectKind.ToBeHidden:
            return "toBeHidden"
        case SpecExpectKind.ToHaveText:
            return "toHaveText"
        case SpecExpectKind.ToContainText:
            return "toContainText"
        case SpecExpectKind.ToHaveCount:
            return "toHaveCount"
        case SpecExpectKind.ToHaveRole:
            return "toHaveRole"
        case SpecExpectKind.ToBeEnabled:
            return "toBeEnabled"
        case SpecExpectKind.ToBeDisabled:
            return "toBeDisabled"
        case SpecExpectKind.ToHaveBounds:
            return "toHaveBounds"
        case SpecExpectKind.ToMatchGolden:
            return "toMatchGolden"
        default:
            return "unknown"
    }
}

export function parseSpecExpectKind(value: string): SpecExpectKind {
    if (value === "toBeVisible") {
        return SpecExpectKind.ToBeVisible
    }
    if (value === "toBeHidden") {
        return SpecExpectKind.ToBeHidden
    }
    if (value === "toHaveText") {
        return SpecExpectKind.ToHaveText
    }
    if (value === "toContainText") {
        return SpecExpectKind.ToContainText
    }
    if (value === "toHaveCount") {
        return SpecExpectKind.ToHaveCount
    }
    if (value === "toHaveRole") {
        return SpecExpectKind.ToHaveRole
    }
    if (value === "toBeEnabled") {
        return SpecExpectKind.ToBeEnabled
    }
    if (value === "toBeDisabled") {
        return SpecExpectKind.ToBeDisabled
    }
    if (value === "toHaveBounds") {
        return SpecExpectKind.ToHaveBounds
    }
    if (value === "toMatchGolden") {
        return SpecExpectKind.ToMatchGolden
    }
    throw new Error(`unknown expect '${value}'`)
}

// ---- Model ----

export interface SpecSetup {
    kind: SpecSetupKind
    /** Registered ets-app factory name (ets-app). */
    // @SuppressWarnings("optional-interface-property")
    app?: string
    /** Case payload file (a2ui-case). */
    // @SuppressWarnings("optional-interface-property")
    caseFile?: string
    // @SuppressWarnings("optional-interface-property")
    frameWidth?: int
    // @SuppressWarnings("optional-interface-property")
    frameHeight?: int
    // @SuppressWarnings("optional-interface-property")
    fontScale?: double
}

export interface SpecStep {
    name: string
    action: SpecActionKind | undefined
    expect: SpecExpectKind | undefined
    selector: SelectorFilter | undefined
    /** text to type / expected text / expected role. `type` replaces the
     * target's text (injectText is set-semantics, like Playwright fill) */
    // @SuppressWarnings("optional-interface-property")
    value?: string
    /** key code for press */
    // @SuppressWarnings("optional-interface-property")
    key?: int
    // @SuppressWarnings("optional-interface-property")
    modifiers?: int
    /** click/scroll position; swipe start */
    // @SuppressWarnings("optional-interface-property")
    x?: int
    // @SuppressWarnings("optional-interface-property")
    y?: int
    // @SuppressWarnings("optional-interface-property")
    deltaX?: int
    // @SuppressWarnings("optional-interface-property")
    deltaY?: int
    /** swipe end */
    // @SuppressWarnings("optional-interface-property")
    toX?: int
    // @SuppressWarnings("optional-interface-property")
    toY?: int
    // @SuppressWarnings("optional-interface-property")
    durationMs?: int
    /** expected count for toHaveCount */
    // @SuppressWarnings("optional-interface-property")
    count?: int
    /** pixel tolerance for toHaveBounds */
    // @SuppressWarnings("optional-interface-property")
    tolerance?: int
    /** per-step auto-wait budget (frames) */
    // @SuppressWarnings("optional-interface-property")
    timeoutFrames?: int
    /** wait state for the wait action */
    // @SuppressWarnings("optional-interface-property")
    waitState?: WaitState
    // @SuppressWarnings("optional-interface-property")
    bounds?: SelectorRect
    /** golden name for toMatchGolden */
    // @SuppressWarnings("optional-interface-property")
    golden?: string
    /** mask selectors for toMatchGolden: each match's bounds are excluded
     * from the pixel comparison (resolved against the current dump) */
    // @SuppressWarnings("optional-interface-property")
    masks?: SelectorFilter[]
}

export interface SpecOptions {
    /** default auto-wait budget for all steps (frames) */
    // @SuppressWarnings("optional-interface-property")
    timeoutFrames?: int
    // @SuppressWarnings("optional-interface-property")
    goldenDir?: string
    // @SuppressWarnings("optional-interface-property")
    platformKey?: string
    // @SuppressWarnings("optional-interface-property")
    imageThreshold?: double
}

export interface QaSpec {
    name: string
    setup: SpecSetup
    steps: SpecStep[]
    options: SpecOptions
}

export class SpecParseError extends Error {
    readonly path: string

    constructor(path: string, message: string) {
        super(`${path}: ${message}`)
        this.path = path
    }
}

// ---- Parsing ----

function optInt(el: jsonx.JsonElement, key: string): int | undefined {
    if (!hasKey(el, key)) {
        return undefined
    }
    return readInt(el, key)
}

function optNumber(el: jsonx.JsonElement, key: string): double | undefined {
    const v = el.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonNumber) {
        return undefined
    }
    return v.asDouble()
}

function parseRect(el: jsonx.JsonElement): SelectorRect {
    return {
        x: readInt(el, "x"),
        y: readInt(el, "y"),
        width: readInt(el, "width"),
        height: readInt(el, "height"),
    }
}

// Keys every step may carry, plus the per-kind additions. The header comment
// promises unknown fields are a parse error — this is that promise, enforced.
const COMMON_STEP_KEYS: string[] = ["name", "action", "expect", "selector", "timeoutFrames"]
const NO_EXTRA_KEYS: string[] = []

const ACTION_KEYS = new Map<string, string[]>([
    ["click", []],
    ["type", ["value"]],
    ["press", ["key", "modifiers"]],
    ["scroll", ["x", "y", "deltaX", "deltaY"]],
    ["swipe", ["x", "y", "toX", "toY", "durationMs"]],
    ["wait", ["waitState"]],
])

const EXPECT_KEYS = new Map<string, string[]>([
    ["toBeVisible", []],
    ["toBeHidden", []],
    ["toHaveText", ["value"]],
    ["toContainText", ["value"]],
    ["toHaveCount", ["count"]],
    ["toHaveRole", ["value"]],
    ["toBeEnabled", []],
    ["toBeDisabled", []],
    ["toHaveBounds", ["bounds", "tolerance"]],
    ["toMatchGolden", ["golden", "masks"]],
])

function rejectUnknownKeys(path: string, where: string, el: jsonx.JsonElement, kind: string, extraKeys: string[]): void {
    const allowed = new Set<string>(COMMON_STEP_KEYS)
    for (let i: int = 0; i < extraKeys.length; i++) {
        allowed.add(extraKeys[i])
    }
    // jsonx iteration yields [key, value] tuples — indexed access only
    // (destructuring in for-of is the documented ESY0186 trap).
    for (const entry of el) {
        const key = entry[0]
        // @SuppressWarnings("constant-condition")
        if (key !== undefined && !allowed.has(key)) {
            throw new SpecParseError(
                path,
                `${where}: unknown field '${key}' for ${kind} — a spec that lies about what it does is worse than no spec`)
        }
    }
}

function parseStep(path: string, el: jsonx.JsonElement, index: int): SpecStep {
    const where = `steps[${index}]`
    const actionText = readString(el, "action")
    const expectText = readString(el, "expect")
    if (actionText.length === 0 && expectText.length === 0) {
        throw new SpecParseError(path, `${where}: step needs an 'action' or an 'expect'`)
    }
    if (actionText.length > 0 && expectText.length > 0) {
        throw new SpecParseError(path, `${where}: step cannot have both 'action' and 'expect'`)
    }

    const selectorEl = el.tryGetElement("selector")
    let selector: SelectorFilter | undefined = undefined
    if (selectorEl !== undefined) {
        try {
            selector = parseSelector(selectorEl)
        } catch (e) {
            throw new SpecParseError(path, `${where}: bad selector — ${e.message}`)
        }
    }

    let action: SpecActionKind | undefined = undefined
    let expect: SpecExpectKind | undefined = undefined
    if (actionText.length > 0) {
        try {
            action = parseSpecActionKind(actionText)
        } catch (e) {
            throw new SpecParseError(path, `${where}: ${e.message}`)
        }
        rejectUnknownKeys(path, where, el, `action '${actionText}'`, ACTION_KEYS.get(actionText) ?? NO_EXTRA_KEYS)
    } else {
        try {
            expect = parseSpecExpectKind(expectText)
        } catch (e) {
            throw new SpecParseError(path, `${where}: ${e.message}`)
        }
        rejectUnknownKeys(path, where, el, `expect '${expectText}'`, EXPECT_KEYS.get(expectText) ?? NO_EXTRA_KEYS)
    }

    const value = readString(el, "value")
    const boundsEl = el.tryGetElement("bounds")
    const waitStateText = readString(el, "waitState")
    const masksEl = el.tryGetElement("masks")
    let masks: SelectorFilter[] | undefined = undefined
    if (masksEl !== undefined) {
        if (masksEl.jsonType !== jsonx.JsonType.JsonArray) {
            throw new SpecParseError(path, `${where}: masks must be an array of selectors`)
        }
        const maskArr = masksEl.asArray()
        const parsed: SelectorFilter[] = []
        for (let i: int = 0; i < maskArr.length; i++) {
            try {
                parsed.push(parseSelector(maskArr[i]))
            } catch (e) {
                throw new SpecParseError(path, `${where}: bad mask selector — ${e.message}`)
            }
        }
        masks = parsed
    }

    const step: SpecStep = {
        name: readString(el, "name"),
        action: action,
        expect: expect,
        selector: selector,
        timeoutFrames: optInt(el, "timeoutFrames"),
        key: optInt(el, "key"),
        modifiers: optInt(el, "modifiers"),
        x: optInt(el, "x"),
        y: optInt(el, "y"),
        deltaX: optInt(el, "deltaX"),
        deltaY: optInt(el, "deltaY"),
        toX: optInt(el, "toX"),
        toY: optInt(el, "toY"),
        durationMs: optInt(el, "durationMs"),
        count: optInt(el, "count"),
        tolerance: optInt(el, "tolerance"),
        bounds: boundsEl !== undefined ? parseRect(boundsEl) : undefined,
        golden: hasKey(el, "golden") ? readString(el, "golden") : undefined,
        masks: masks,
        waitState: undefined,
    }
    if (value.length > 0) {
        step.value = value
    }
    if (waitStateText.length > 0) {
        try {
            step.waitState = parseWaitState(waitStateText)
        } catch (e) {
            throw new SpecParseError(path, `${where}: ${e.message}`)
        }
    }
    if (step.name.length === 0) {
        step.name = action !== undefined ? specActionKindToString(action) : specExpectKindToString(expect!)
    }

    validateStep(path, where, step)
    return step
}

function validateStep(path: string, where: string, step: SpecStep): void {
    const action = step.action
    if (action !== undefined) {
        if (action === SpecActionKind.Click) {
            if (step.selector === undefined && (step.x === undefined || step.y === undefined)) {
                throw new SpecParseError(path, `${where}: click needs a selector or x/y`)
            }
        } else if (action === SpecActionKind.Type) {
            if (step.selector === undefined) {
                throw new SpecParseError(path, `${where}: type needs a selector`)
            }
            if (step.value === undefined) {
                throw new SpecParseError(path, `${where}: type needs a value`)
            }
        } else if (action === SpecActionKind.Press) {
            if (step.key === undefined) {
                throw new SpecParseError(path, `${where}: press needs a key`)
            }
        } else if (action === SpecActionKind.Scroll) {
            if (step.x === undefined || step.y === undefined
                || step.deltaX === undefined || step.deltaY === undefined) {
                throw new SpecParseError(path, `${where}: scroll needs x, y, deltaX, deltaY`)
            }
        } else if (action === SpecActionKind.Swipe) {
            if (step.x === undefined || step.y === undefined
                || step.toX === undefined || step.toY === undefined) {
                throw new SpecParseError(path, `${where}: swipe needs x, y, toX, toY`)
            }
        }
        // Wait: everything optional
        return
    }

    const expect = step.expect!
    if (expect === SpecExpectKind.ToHaveText || expect === SpecExpectKind.ToContainText
        || expect === SpecExpectKind.ToHaveRole) {
        if (step.value === undefined) {
            throw new SpecParseError(path, `${where}: ${specExpectKindToString(expect)} needs a value`)
        }
    } else if (expect === SpecExpectKind.ToHaveCount) {
        if (step.count === undefined) {
            throw new SpecParseError(path, `${where}: toHaveCount needs a count`)
        }
    } else if (expect === SpecExpectKind.ToHaveBounds) {
        if (step.bounds === undefined) {
            throw new SpecParseError(path, `${where}: toHaveBounds needs bounds`)
        }
    } else if (expect === SpecExpectKind.ToMatchGolden) {
        if (step.golden === undefined) {
            throw new SpecParseError(path, `${where}: toMatchGolden needs a golden name`)
        }
    }
    if (step.masks !== undefined && expect !== SpecExpectKind.ToMatchGolden) {
        throw new SpecParseError(path, `${where}: masks are only valid on toMatchGolden`)
    }
    // toMatchGolden captures the whole frame — every other expect targets a selector
    if (step.selector === undefined && expect !== SpecExpectKind.ToMatchGolden) {
        throw new SpecParseError(path, `${where}: expects need a selector`)
    }
}

/**
 * Parse a spec from JSON text. Throws SpecParseError (with the given path
 * for error reporting) on any malformed input.
 */
export function parseSpec(text: string, path: string = "<spec>"): QaSpec {
    let root: jsonx.JsonElement
    try {
        root = JSON.parseJsonElement(text)
    } catch (e) {
        throw new SpecParseError(path, `invalid JSON — ${e.message}`)
    }
    if (root.jsonType !== jsonx.JsonType.JsonObject) {
        throw new SpecParseError(path, "root must be an object")
    }

    const name = readString(root, "name")
    if (name.length === 0) {
        throw new SpecParseError(path, "spec needs a name")
    }

    const setupEl = root.tryGetElement("setup")
    if (setupEl === undefined || setupEl.jsonType !== jsonx.JsonType.JsonObject) {
        throw new SpecParseError(path, "spec needs a setup object")
    }
    const kindText = readString(setupEl, "kind")
    let kind: SpecSetupKind
    try {
        kind = parseSpecSetupKind(kindText)
    } catch (e) {
        throw new SpecParseError(path, `setup: ${e.message}`)
    }
    const app = readString(setupEl, "app")
    const caseFile = readString(setupEl, "caseFile")
    if (kind === SpecSetupKind.EtsApp && app.length === 0) {
        throw new SpecParseError(path, "setup kind ets-app needs an app name")
    }
    if (kind === SpecSetupKind.A2uiCase && caseFile.length === 0) {
        throw new SpecParseError(path, "setup kind a2ui-case needs a caseFile")
    }
    const setup: SpecSetup = {
        kind: kind,
        frameWidth: optInt(setupEl, "frameWidth"),
        frameHeight: optInt(setupEl, "frameHeight"),
        fontScale: optNumber(setupEl, "fontScale"),
    }
    if (app.length > 0) {
        setup.app = app
    }
    if (caseFile.length > 0) {
        setup.caseFile = caseFile
    }

    const stepsEl = root.tryGetElement("steps")
    if (stepsEl === undefined || stepsEl.jsonType !== jsonx.JsonType.JsonArray) {
        throw new SpecParseError(path, "spec needs a steps array")
    }
    const stepsArr = stepsEl.asArray()
    if (stepsArr.length === 0) {
        throw new SpecParseError(path, "spec needs at least one step")
    }
    const steps: SpecStep[] = []
    for (let i: int = 0; i < stepsArr.length; i++) {
        const el = stepsArr[i]
        if (el.jsonType !== jsonx.JsonType.JsonObject) {
            throw new SpecParseError(path, `steps[${i}]: must be an object`)
        }
        steps.push(parseStep(path, el, i))
    }

    const optionsEl = root.tryGetElement("options")
    const options: SpecOptions = {}
    if (optionsEl !== undefined && optionsEl.jsonType === jsonx.JsonType.JsonObject) {
        options.timeoutFrames = optInt(optionsEl, "timeoutFrames")
        options.goldenDir = hasKey(optionsEl, "goldenDir") ? readString(optionsEl, "goldenDir") : undefined
        options.platformKey = hasKey(optionsEl, "platformKey") ? readString(optionsEl, "platformKey") : undefined
        options.imageThreshold = optNumber(optionsEl, "imageThreshold")
    }

    return { name: name, setup: setup, steps: steps, options: options }
}

/** Read and parse a spec file. */
export function parseSpecFile(path: string): QaSpec {
    let text: string
    try {
        text = readFileSync(path)
    } catch (e) {
        throw new SpecParseError(path, `cannot read — ${e.message}`)
    }
    return parseSpec(text, path)
}
