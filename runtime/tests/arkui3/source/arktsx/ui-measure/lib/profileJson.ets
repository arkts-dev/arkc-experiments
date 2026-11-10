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
 * The harness's profile input — one JSON file describing HOW to judge:
 * which built-in aesthetic profile, which theme to render under, which
 * cascade layers to run, and the drift tolerance the baseline check uses.
 * Strict by design: an unknown key is a usage error, not a silent default.
 */

import { parseAestheticProfile } from "arktsx.aesthetics"

export const PROFILE_THEME_LIGHT: string = "light"
export const PROFILE_THEME_DARK: string = "dark"

export class MeasureLayers {
    readonly l0: boolean
    readonly l1: boolean
    readonly l2: boolean
    readonly l3: boolean

    constructor(l0: boolean, l1: boolean, l2: boolean, l3: boolean) {
        this.l0 = l0
        this.l1 = l1
        this.l2 = l2
        this.l3 = l3
    }
}

/** Judge wiring from the profile file; the API key is read from the named
 *  environment variable at use time — keys never live in profile files. */
export class MeasureJudge {
    readonly model: string
    readonly endpoint: string
    readonly apiKeyEnv: string

    constructor(model: string, endpoint: string, apiKeyEnv: string) {
        this.model = model
        this.endpoint = endpoint
        this.apiKeyEnv = apiKeyEnv
    }
}

export class MeasureProfile {
    readonly profile: string
    readonly theme: string
    readonly intent: string
    readonly aestheticPreference: string
    readonly layers: MeasureLayers
    readonly judge: MeasureJudge | undefined
    readonly frameWidth: int
    readonly frameHeight: int
    readonly ignoreGates: boolean
    readonly toleranceScore: double

    constructor(
        profile: string,
        theme: string,
        intent: string,
        aestheticPreference: string,
        layers: MeasureLayers,
        judge: MeasureJudge | undefined,
        frameWidth: int,
        frameHeight: int,
        ignoreGates: boolean,
        toleranceScore: double
    ) {
        this.profile = profile
        this.theme = theme
        this.intent = intent
        this.aestheticPreference = aestheticPreference
        this.layers = layers
        this.judge = judge
        this.frameWidth = frameWidth
        this.frameHeight = frameHeight
        this.ignoreGates = ignoreGates
        this.toleranceScore = toleranceScore
    }
}

/** Thrown by parseMeasureProfile on malformed input; the CLI turns it into a usage error (exit 2). */
export class ProfileError extends Error {
    constructor(message: string) {
        super(message)
    }
}

const DEFAULT_FRAME_WIDTH: int = 360
const DEFAULT_FRAME_HEIGHT: int = 800
const DEFAULT_TOLERANCE: double = 0.05

export function parseMeasureProfile(text: string): MeasureProfile {
    let root: jsonx.JsonElement
    try {
        root = JSON.parseJsonElement(text)
    } catch (_notJson) {
        throw new ProfileError("profile: not valid JSON")
    }
    if (root.jsonType !== jsonx.JsonType.JsonObject) {
        throw new ProfileError("profile: top level must be an object")
    }
    checkKnownKeys(root, "profile", ["profile", "theme", "intent", "aestheticPreference", "layers", "judge", "frame", "ignoreGates", "tolerance"])

    const profile = requiredString(root, "profile")
    try {
        parseAestheticProfile(profile)
    } catch (_unknownProfile) {
        throw new ProfileError(`profile: unknown aesthetic profile '${profile}' (expected us, eu, cn or jp)`)
    }

    let theme = PROFILE_THEME_LIGHT
    const themeEl = optional(root, "theme")
    if (themeEl !== undefined) {
        theme = requiredString(root, "theme")
        if (theme !== PROFILE_THEME_LIGHT && theme !== PROFILE_THEME_DARK) {
            throw new ProfileError(`profile: theme must be '${PROFILE_THEME_LIGHT}' or '${PROFILE_THEME_DARK}', got '${theme}'`)
        }
    }

    const intent = optionalString(root, "intent") ?? ""
    const aestheticPreference = optionalString(root, "aestheticPreference") ?? ""

    let layers = new MeasureLayers(true, true, false, false)
    const layersEl = optional(root, "layers")
    if (layersEl !== undefined) {
        layers = parseLayers(layersEl)
    }

    let judge: MeasureJudge | undefined = undefined
    const judgeEl = optional(root, "judge")
    if (judgeEl !== undefined && judgeEl.jsonType !== jsonx.JsonType.JsonNull) {
        judge = parseJudge(judgeEl)
    }

    let frameWidth = DEFAULT_FRAME_WIDTH
    let frameHeight = DEFAULT_FRAME_HEIGHT
    const frameEl = optional(root, "frame")
    if (frameEl !== undefined) {
        const frame = frameEl
        if (frame.jsonType !== jsonx.JsonType.JsonObject) {
            throw new ProfileError("profile: frame must be an object")
        }
        checkKnownKeys(frame, "frame", ["width", "height"])
        frameWidth = positiveInt(frame, "width", "frame.width")
        frameHeight = positiveInt(frame, "height", "frame.height")
    }

    let ignoreGates = false
    const gatesEl = optional(root, "ignoreGates")
    if (gatesEl !== undefined) {
        ignoreGates = readBool(gatesEl, "ignoreGates")
    }

    let toleranceScore = DEFAULT_TOLERANCE
    const toleranceEl = optional(root, "tolerance")
    if (toleranceEl !== undefined) {
        const tolerance = toleranceEl
        if (tolerance.jsonType !== jsonx.JsonType.JsonObject) {
            throw new ProfileError("profile: tolerance must be an object")
        }
        checkKnownKeys(tolerance, "tolerance", ["score"])
        const scoreEl = tolerance.tryGetElement("score")
        if (scoreEl !== undefined && scoreEl.jsonType === jsonx.JsonType.JsonNumber) {
            const value = scoreEl.tryAsDouble() ?? 0.0
            if (value <= 0.0 || value > 1.0) {
                throw new ProfileError(`profile: tolerance.score must be in (0, 1], got ${value.toString()}`)
            }
            toleranceScore = value
        }
    }

    return new MeasureProfile(
        profile, theme, intent, aestheticPreference, layers, judge,
        frameWidth, frameHeight, ignoreGates, toleranceScore)
}

function parseLayers(el: jsonx.JsonElement): MeasureLayers {
    if (el.jsonType !== jsonx.JsonType.JsonObject) {
        throw new ProfileError("profile: layers must be an object")
    }
    checkKnownKeys(el, "layers", ["l0", "l1", "l2", "l3"])
    return new MeasureLayers(
        layerFlag(el, "l0", true),
        layerFlag(el, "l1", true),
        layerFlag(el, "l2", false),
        layerFlag(el, "l3", false))
}

function parseJudge(el: jsonx.JsonElement): MeasureJudge {
    if (el.jsonType !== jsonx.JsonType.JsonObject) {
        throw new ProfileError("profile: judge must be an object or null")
    }
    checkKnownKeys(el, "judge", ["model", "endpoint", "apiKeyEnv"])
    const model = requiredString(el, "model")
    const apiKeyEnv = requiredString(el, "apiKeyEnv")
    if (model.length === 0) {
        throw new ProfileError("profile: judge.model must not be empty")
    }
    if (apiKeyEnv.length === 0) {
        throw new ProfileError("profile: judge.apiKeyEnv must not be empty")
    }
    const endpoint = optionalString(el, "endpoint") ?? ""
    return new MeasureJudge(model, endpoint, apiKeyEnv)
}

function layerFlag(el: jsonx.JsonElement, name: string, fallback: boolean): boolean {
    const value = el.tryGetElement(name)
    if (value === undefined) return fallback
    return readBool(value, `layers.${name}`)
}

function optional(root: jsonx.JsonElement, key: string): jsonx.JsonElement | undefined {
    const value = root.tryGetElement(key)
    return value
}

function optionalString(root: jsonx.JsonElement, key: string): string | undefined {
    const value = root.tryGetElement(key)
    if (value === undefined) return undefined
    if (value.jsonType !== jsonx.JsonType.JsonString) {
        throw new ProfileError(`profile: ${key} must be a string`)
    }
    return value.asString()
}

function requiredString(root: jsonx.JsonElement, key: string): string {
    const value = root.tryGetElement(key)
    if (value === undefined || value.jsonType !== jsonx.JsonType.JsonString) {
        throw new ProfileError(`profile: ${key} is required and must be a string`)
    }
    return value.asString()
}

function positiveInt(root: jsonx.JsonElement, key: string, where: string): int {
    const value = root.tryGetElement(key)
    if (value === undefined || value.jsonType !== jsonx.JsonType.JsonNumber) {
        throw new ProfileError(`profile: ${where} is required and must be a number`)
    }
    const parsed = value.tryAsLong()
    if (parsed === undefined || parsed <= 0) {
        throw new ProfileError(`profile: ${where} must be a positive integer`)
    }
    return parsed.toInt()
}

function readBool(value: jsonx.JsonElement, where: string): boolean {
    // jsonx has no JsonBoolean member — booleans are JsonTrue/JsonFalse.
    if (value.jsonType === jsonx.JsonType.JsonTrue) return true
    if (value.jsonType === jsonx.JsonType.JsonFalse) return false
    throw new ProfileError(`profile: ${where} must be a boolean`)
}

function checkKnownKeys(el: jsonx.JsonElement, where: string, known: string[]): void {
    for (const entry of el) {
        const key = entry[0]
        let recognized = false
        for (let i = 0; i < known.length; i++) {
            if (known[i] === key) {
                recognized = true
                break
            }
        }
        if (!recognized) {
            throw new ProfileError(`profile: unknown key '${key}' in ${where}`)
        }
    }
}
