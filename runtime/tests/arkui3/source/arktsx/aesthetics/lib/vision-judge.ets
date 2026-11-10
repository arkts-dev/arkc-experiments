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
 * L3 — remote vision-LLM judge: scores a screenshot against a 1..5 rubric and
 * emits findings in the shared violation vocabulary. Two wire formats are
 * auto-selected: OpenAI chat, except UIF/deepseek-backed models through the
 * LiteLLM proxy, which need the Anthropic /v1/messages route.
 */

import { HttpClientInterface } from "arktsx.http-client"
import { BaseClient, LLMOptions, getDefaultVisionModel, getLlmEndpointForProvider } from "arktsx.llm"
import { llmVendorResolverKey, vendorFromModel } from "arktsx.llm"
import { Process } from "arktsx.io"
import {
    AestheticSeverity,
    AestheticAxis,
    allAxes,
    axisName,
    parseAestheticAxis
} from "./types"
import { AestheticProfile } from "./profiles"

const MAX_RESPONSE_BYTES: int = 4 * 1024 * 1024
const DEFAULT_TIMEOUT_MS: int = 120000
const MAX_INTENT_LENGTH: int = 400

export class VisionJudgeConfig {
    endpoint: string = ""
    model: string = ""
    apiKey: string = ""
    /** Anthropic /v1/messages wire format instead of OpenAI chat. */
    anthropicFormat: boolean = false
    timeoutMs: int = DEFAULT_TIMEOUT_MS
    maxTokens: int = 4096

    constructor() {
    }
}

/**
 * Resolve judge wiring from the environment:
 * AESTHETICS_VISION_{MODEL,ENDPOINT,API_KEY} override; otherwise the default
 * vision model + its provider endpoint, with the LiteLLM Anthropic route for
 * UIF-backed models. Returns undefined when no API key is available.
 */
/**
 * The request shape a model needs: UIF/deepseek-backed vision models through
 * the LiteLLM proxy drop image content in the OpenAI chat shape, so they take
 * the Anthropic /v1/messages route instead.
 */
function needsAnthropicShape(model: string): boolean {
    return model.startsWith("UIF/")
}

/**
 * Normalize a user-supplied endpoint: a full route passes through (a chat-
 * completions route on an Anthropic-shape model is swapped, mirroring the
 * derived-endpoint rule), and a bare proxy base URL is completed with the
 * path the request shape needs — pasting "https://proxy:10443/" must work,
 * not POST to the root and 405.
 */
function completeEndpoint(endpoint: string, anthropicShape: boolean): string {
    let base = endpoint
    while (base.length > 0 && base.charCodeAt(base.length - 1) === 47) { // '/'
        base = base.substring(0, base.length - 1)
    }
    const schemeSeparator = base.indexOf("://")
    const hostStart = schemeSeparator < 0 ? 0 : schemeSeparator + 3
    const pathStart = base.indexOf("/", hostStart)
    if (pathStart < 0) {
        return base + (anthropicShape ? "/v1/messages" : "/v1/chat/completions")
    }
    if (anthropicShape && base.endsWith("/chat/completions")) {
        return base.substring(0, base.length - "/chat/completions".length) + "/messages"
    }
    return base
}

/**
 * Judge wiring from explicit values (a settings UI, a caller's own config):
 * empty model falls back to the registry default, empty endpoint to the
 * provider's resolver, and a base-URL endpoint is completed per shape.
 * Returns undefined without an api key — an unconfigured judge skips cleanly
 * rather than failing at request time.
 */
export function visionJudgeConfigFromValues(model: string, apiKey: string, endpoint: string): VisionJudgeConfig | undefined {
    if (apiKey.length === 0) {
        return undefined
    }
    const config = new VisionJudgeConfig()
    config.model = model.length > 0 ? model : getDefaultVisionModel()
    const anthropicShape = needsAnthropicShape(config.model)
    if (endpoint.length === 0) {
        config.endpoint = getLlmEndpointForProvider(llmVendorResolverKey(vendorFromModel(config.model)))
        if (anthropicShape && config.endpoint.endsWith("/chat/completions")) {
            config.endpoint = config.endpoint.substring(0, config.endpoint.length - "/chat/completions".length) + "/messages"
        }
    } else {
        config.endpoint = completeEndpoint(endpoint, anthropicShape)
    }
    config.apiKey = apiKey
    config.anthropicFormat = config.endpoint.endsWith("/v1/messages")
    if (config.anthropicFormat) {
        config.maxTokens = 8192
    }
    return config
}

export function visionJudgeConfigFromEnv(): VisionJudgeConfig | undefined {
    const env = Process.current()
    return visionJudgeConfigFromValues(
        env.getEnv("AESTHETICS_VISION_MODEL"),
        firstNonEmpty([
            env.getEnv("AESTHETICS_VISION_API_KEY"),
            env.getEnv("LITELLM_API_KEY"),
            env.getEnv("GLM_API_KEY"),
            env.getEnv("OPENROUTER_API_KEY"),
            env.getEnv("API_KEY")
        ]),
        env.getEnv("AESTHETICS_VISION_ENDPOINT"))
}

/** One screen to judge: JPEG payload plus the citation vocabulary. */
export class JudgedScreen {
    readonly screenId: string
    readonly jpegBase64: string
    /** Component ids the model may cite; empty means pixel-region judging. */
    readonly componentIds: string[]
    /** What the screen was supposed to show (fit-to-intent axis). */
    readonly intent: string
    /** Free text describing the profile's preferred aesthetics. */
    readonly aestheticPreference: string

    constructor(
        screenId: string,
        jpegBase64: string,
        componentIds: string[],
        intent: string,
        aestheticPreference: string = ""
    ) {
        this.screenId = screenId
        this.jpegBase64 = jpegBase64
        this.componentIds = componentIds
        this.intent = intent
        this.aestheticPreference = aestheticPreference
    }
}

/** An L3 finding — mirrors AestheticViolation's fields. */
export class JudgeFinding {
    readonly id: string
    readonly axis: AestheticAxis
    readonly severity: AestheticSeverity
    readonly rule: string
    readonly observed: string
    readonly expected: string
    readonly directive: string

    constructor(
        id: string,
        axis: AestheticAxis,
        severity: AestheticSeverity,
        rule: string,
        observed: string,
        expected: string,
        directive: string
    ) {
        this.id = id
        this.axis = axis
        this.severity = severity
        this.rule = rule
        this.observed = observed
        this.expected = expected
        this.directive = directive
    }
}

/** The parsed judge verdict; axes are normalized 0..1. */
export class JudgeVerdict {
    readonly axes: Map<string, double>
    readonly findings: JudgeFinding[]
    readonly summary: string
    readonly discardedFindings: int

    constructor(axes: Map<string, double>, findings: JudgeFinding[], summary: string, discardedFindings: int) {
        this.axes = axes
        this.findings = findings
        this.summary = summary
        this.discardedFindings = discardedFindings
    }
}

export class PairwiseVerdict {
    readonly winner: string
    readonly reason: string
    readonly orderSwapped: boolean

    constructor(winner: string, reason: string, orderSwapped: boolean) {
        this.winner = winner
        this.reason = reason
        this.orderSwapped = orderSwapped
    }
}

/** Shared rubric — every axis anchored 1..5, findings must be falsifiable.
 *  `intent`/`aestheticPreference` are operator-authored profile content, not
 *  end-user input — they are trusted, so verbatim interpolation here is a
 *  deliberate trust-boundary choice, not an injection vector. */
function rubricText(profile: AestheticProfile, componentIds: string[], intent: string, aestheticPreference: string): string {
    const cappedIntent = intent.length > MAX_INTENT_LENGTH ? intent.substring(0, MAX_INTENT_LENGTH) : intent
    const cappedPreference = aestheticPreference.length > MAX_INTENT_LENGTH
        ? aestheticPreference.substring(0, MAX_INTENT_LENGTH) : aestheticPreference
    let rubric = "You are judging a mobile UI screenshot for visual quality.\n\n"
    rubric += `Judge persona: ${profile.persona}\n`
    if (cappedPreference.length > 0) {
        rubric += `\nPreferred aesthetics: ${cappedPreference}\n`
    }
    rubric += "\nScore each axis from 1 (broken) to 5 (exemplary):\n"
    rubric += "- hierarchy: one clear dominant element; clear visual order of importance\n"
    rubric += "- alignment: element edges on a shared grid; no stray positions\n"
    rubric += "- spacing: consistent gaps and padding; no cramped or detached groups\n"
    rubric += "- contrast: text legible against its background; deliberate emphasis\n"
    rubric += "- color: harmonized palette; saturation appropriate to the persona\n"
    rubric += "- typography: few families, clear scale steps, readable line lengths\n"
    rubric += "- consistency: same patterns for same purposes across the screen\n"
    rubric += "- affordance: interactive elements look interactive\n"
    if (cappedIntent.length > 0) {
        rubric += "- fit: the screen shows what was asked: " + cappedIntent + "\n"
    }
    rubric += `\nPersona's emphasis: ${profile.rubricDelta}\n`
    rubric += "Reply with JSON only, no prose outside it:\n"
    rubric += '{"axes": {"hierarchy": 1-5, "alignment": 1-5, "spacing": 1-5, "contrast": 1-5, '
    rubric += '"color": 1-5, "typography": 1-5, "consistency": 1-5, "affordance": 1-5'
    if (cappedIntent.length > 0) {
        rubric += ', "fit": 1-5'
    }
    rubric += '}, "findings": [{"id": "<component id or region>", "axis": "<axis name>", '
    rubric += '"severity": "info"|"warn"|"gate", "rule": "<the norm violated>", '
    rubric += '"observed": "<what you see, with a number or position>", '
    rubric += '"expected": "<the target state>", "directive": "<imperative fix with a magnitude>"}], '
    rubric += '"summary": "<one sentence>"}\n'
    rubric += "Every finding MUST cite evidence (a component id when the list below is given, "
    rubric += "otherwise a region like 'top-left card').\n"
    rubric += "Every directive MUST be executable as-is, naming the change AND its magnitude: "
    rubric += "'darken the title text by ~20% (to about #666666)', 'increase the gap between the "
    rubric += "cards from 6px to 12px', 'enlarge the hero image by ~30%'. A directive without a "
    rubric += "number ('improve contrast', 'darken colors') is discarded unread.\n"
    if (componentIds.length > 0) {
        rubric += `Component ids you may cite: ${componentIds.join(", ")}\n`
    }
    return rubric
}

/** The L3 judge client; cancellation/shutdown conventions inherited. */
export class VisionJudge extends BaseClient {
    private judgeConfig: VisionJudgeConfig

    constructor(httpClient: HttpClientInterface, config: VisionJudgeConfig) {
        const options = new LLMOptions()
        options.apiKey = config.apiKey
        options.apiUrl = config.endpoint
        options.model = config.model
        options.timeout = config.timeoutMs
        super(httpClient, options)
        this.judgeConfig = config
    }

    async judge(screen: JudgedScreen, profile: AestheticProfile): Promise<JudgeVerdict> {
        const rubric = rubricText(profile, screen.componentIds, screen.intent, screen.aestheticPreference)
        const content = await this.requestContent([
            this.imagePart(screen.jpegBase64),
            this.textPart(rubric)
        ], rubric)
        return parseJudgeVerdict(content, screen.componentIds)
    }

    /** One-shot pairwise; order is shuffled and reported back. */
    async compare(a: JudgedScreen, b: JudgedScreen, profile: AestheticProfile, swapOrder: boolean): Promise<PairwiseVerdict> {
        const first = swapOrder ? b : a
        const second = swapOrder ? a : b
        const prompt = "Compare these two mobile UI screenshots for visual quality.\n\n"
            + `Judge persona: ${profile.persona}\n\n`
            + "Image 1 is option A; image 2 is option B. Reply with JSON only: "
            + '{"winner": "a"|"b"|"tie", "reason": "<one sentence>"}'
        const content = await this.requestContent([
            this.imagePart(first.jpegBase64),
            this.imagePart(second.jpegBase64),
            this.textPart(prompt)
        ], prompt)
        return parsePairwiseVerdict(content, swapOrder)
    }

    /** Image content part in the active wire format. */
    private imagePart(jpegBase64: string): jsonx.JsonElement {
        const part = new jsonx.JsonElement()
        if (this.judgeConfig.anthropicFormat) {
            const source = new jsonx.JsonElement()
            source.setElement("type", jsonx.JsonElement.createString("base64"))
            source.setElement("media_type", jsonx.JsonElement.createString("image/jpeg"))
            source.setElement("data", jsonx.JsonElement.createString(jpegBase64))
            part.setElement("type", jsonx.JsonElement.createString("image"))
            part.setElement("source", source)
            return part
        }
        const imageUrl = new jsonx.JsonElement()
        imageUrl.setElement("url", jsonx.JsonElement.createString(`data:image/jpeg;base64,${jpegBase64}`))
        part.setElement("type", jsonx.JsonElement.createString("image_url"))
        part.setElement("image_url", imageUrl)
        return part
    }

    /** Text content part (same shape in both formats). */
    private textPart(text: string): jsonx.JsonElement {
        const part = new jsonx.JsonElement()
        part.setElement("type", jsonx.JsonElement.createString("text"))
        part.setElement("text", jsonx.JsonElement.createString(text))
        return part
    }

    /** Both orders, agreement required — tie on disagreement (bias guard). */
    async compareBothOrders(a: JudgedScreen, b: JudgedScreen, profile: AestheticProfile): Promise<PairwiseVerdict> {
        const first = await this.compare(a, b, profile, false)
        const second = await this.compare(a, b, profile, true)
        if (first.winner === second.winner) {
            return first
        }
        return new PairwiseVerdict("tie", `orders disagree (${first.winner} vs ${second.winner}): ${first.reason}`, false)
    }

    private async requestContent(
        parts: jsonx.JsonElement[],
        systemPrompt: string
    ): Promise<string> {
        this.checkShutdown()
        const body = this.judgeConfig.anthropicFormat
            ? anthropicBody(this.judgeConfig, parts, systemPrompt)
            : openAiBody(this.judgeConfig, parts)
        const headers: string[] = ["Content-Type: application/json"]
        if (this.judgeConfig.anthropicFormat) {
            headers.push(`x-api-key: ${this.judgeConfig.apiKey}`)
            headers.push("anthropic-version: 2023-06-01")
        } else {
            headers.push(`Authorization: Bearer ${this.judgeConfig.apiKey}`)
        }
        const response = await this.httpClient.request(this.judgeConfig.endpoint, "POST", {
            body: JSON.stringifyJsonElement(body),
            headers: headers,
            timeout: this.judgeConfig.timeoutMs,
            connectTimeout: 30
        })
        const chunks: string[] = []
        let totalBytes: int = 0
        while (true) {
            if (this.cancellationRequested) {
                throw new Error("Request cancelled")
            }
            const chunk = await response.reader.read()
            if (chunk === undefined) break
            chunks.push(chunk)
            totalBytes += chunk.length
            if (totalBytes > MAX_RESPONSE_BYTES) {
                throw new Error("judge response too large")
            }
        }
        await response.reader.close()
        const statusCode = await response.getStatusCode()
        const responseBody = chunks.join("")
        if (statusCode < 200 || statusCode >= 300) {
            // The endpoint travels with the status: a 404/405 is almost always
            // a wrong route, and the layer status is the only place it surfaces.
            throw new Error(`judge HTTP ${statusCode} from ${this.judgeConfig.endpoint} as ${this.judgeConfig.model}`)
        }
        const root = JSON.parseJsonElement(responseBody)
        if (this.judgeConfig.anthropicFormat) {
            return extractAnthropicText(root)
        }
        return extractOpenAiText(root)
    }
}

function openAiBody(config: VisionJudgeConfig, parts: jsonx.JsonElement[]): jsonx.JsonElement {
    const message = new jsonx.JsonElement()
    message.setElement("role", jsonx.JsonElement.createString("user"))
    message.setElement("content", jsonx.JsonElement.createArray(parts))
    // GLM-family endpoints accept an explicit thinking toggle; harmless
    // elsewhere (smarty precedent).
    const thinking = new jsonx.JsonElement()
    thinking.setElement("type", jsonx.JsonElement.createString("disabled"))
    const body = new jsonx.JsonElement()
    body.setElement("model", jsonx.JsonElement.createString(config.model))
    body.setElement("max_tokens", jsonx.JsonElement.createInteger(config.maxTokens))
    body.setElement("thinking", thinking)
    body.setElement("messages", jsonx.JsonElement.createArray([message]))
    return body
}

function anthropicBody(config: VisionJudgeConfig, parts: jsonx.JsonElement[], systemPrompt: string): jsonx.JsonElement {
    const message = new jsonx.JsonElement()
    message.setElement("role", jsonx.JsonElement.createString("user"))
    message.setElement("content", jsonx.JsonElement.createArray(parts))
    const body = new jsonx.JsonElement()
    body.setElement("model", jsonx.JsonElement.createString(config.model))
    body.setElement("max_tokens", jsonx.JsonElement.createInteger(config.maxTokens))
    body.setElement("system", jsonx.JsonElement.createString(systemPrompt))
    body.setElement("messages", jsonx.JsonElement.createArray([message]))
    return body
}

function extractOpenAiText(root: jsonx.JsonElement): string {
    const choices = root.tryGetElement("choices")
    if (choices === undefined || choices.jsonType !== jsonx.JsonType.JsonArray) {
        throw new Error("judge response missing choices")
    }
    const first = choices.asArray()[0]
    const message = first.tryGetElement("message")
    if (message === undefined) {
        throw new Error("judge response missing message")
    }
    const content = message.tryGetElement("content")
    if (content === undefined || content.jsonType !== jsonx.JsonType.JsonString) {
        throw new Error("judge response missing content")
    }
    return content.asString()
}

function extractAnthropicText(root: jsonx.JsonElement): string {
    const content = root.tryGetElement("content")
    if (content === undefined || content.jsonType !== jsonx.JsonType.JsonArray) {
        throw new Error("judge response missing content array")
    }
    let text = ""
    const blocks = content.asArray()
    for (let i = 0; i < blocks.length; i++) {
        const blockType = blocks[i].tryGetElement("type")
        if (blockType !== undefined && blockType.jsonType === jsonx.JsonType.JsonString && blockType.asString() === "text") {
            const textElem = blocks[i].tryGetElement("text")
            if (textElem !== undefined && textElem.jsonType === jsonx.JsonType.JsonString) {
                text += textElem.asString()
            }
        }
    }
    return text
}

function firstNonEmpty(values: string[]): string {
    for (let i = 0; i < values.length; i++) {
        if (values[i].length > 0) return values[i]
    }
    return ""
}

function containsDigit(text: string): boolean {
    for (let i = 0; i < text.length; i++) {
        const code = text.charCodeAt(i)
        if (code >= 48 && code <= 57) return true // '0'..'9'
    }
    return false
}

/**
 * Parse a judge reply into a verdict. Pure — unit-testable with fixtures.
 * Strips markdown fences, normalizes axis scores to 0..1 (values above 1 are
 * treated as 1..5 anchors), and discards findings whose id is not in
 * componentIds (when that list is non-empty) or whose directive is empty —
 * the mechanically checkable waffle filter. Throws when nothing survives.
 */
export function parseJudgeVerdict(content: string, componentIds: string[]): JudgeVerdict {
    const stripped = stripJsonFences(content)
    const root = JSON.parseJsonElement(stripped)
    if (root.jsonType !== jsonx.JsonType.JsonObject) {
        throw new Error("judge response is not a JSON object")
    }

    const axes = new Map<string, double>()
    const axesElem = root.tryGetElement("axes")
    let sawAnyAxis = false
    if (axesElem !== undefined && axesElem.jsonType === jsonx.JsonType.JsonObject) {
        const knownAxes = allAxes()
        for (let i = 0; i < knownAxes.length; i++) {
            const name = axisName(knownAxes[i])
            const valueElem = axesElem.tryGetElement(name)
            if (valueElem === undefined || valueElem.jsonType !== jsonx.JsonType.JsonNumber) continue
            axes.set(name, normalizeAnchor(valueElem.asDouble()))
            sawAnyAxis = true
        }
    }

    const findings: JudgeFinding[] = []
    let discarded: int = 0
    const findingsElem = root.tryGetElement("findings")
    if (findingsElem !== undefined && findingsElem.jsonType === jsonx.JsonType.JsonArray) {
        const array = findingsElem.asArray()
        for (let i = 0; i < array.length; i++) {
            const parsed = parseFinding(array[i], componentIds)
            if (parsed === undefined) {
                discarded++
            } else {
                findings.push(parsed)
            }
        }
    }

    if (!sawAnyAxis && findings.length === 0) {
        throw new Error("judge response unusable: no axes and no citable findings")
    }

    let summary = ""
    const summaryElem = root.tryGetElement("summary")
    if (summaryElem !== undefined && summaryElem.jsonType === jsonx.JsonType.JsonString) {
        summary = summaryElem.asString()
    }
    return new JudgeVerdict(axes, findings, summary, discarded)
}

function parseFinding(elem: jsonx.JsonElement, componentIds: string[]): JudgeFinding | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const directiveElem = elem.tryGetElement("directive")
    if (directiveElem === undefined || directiveElem.jsonType !== jsonx.JsonType.JsonString) return undefined
    const directive = directiveElem.asString()
    if (directive.trim().length === 0) return undefined
    // Actionability filter: a directive with no number names no magnitude, so
    // the fix is not executable ("darken it" vs "darken by 15%") — discard.
    if (!containsDigit(directive)) return undefined
    const idElem = elem.tryGetElement("id")
    const id = idElem !== undefined && idElem.jsonType === jsonx.JsonType.JsonString ? idElem.asString() : ""
    if (componentIds.length > 0 && componentIds.indexOf(id) < 0) {
        // Waffle filter: the finding cites an id the screen does not have.
        return undefined
    }
    const axisElem = elem.tryGetElement("axis")
    let axis = AestheticAxis.CONSISTENCY
    if (axisElem !== undefined && axisElem.jsonType === jsonx.JsonType.JsonString) {
        try {
            axis = parseAestheticAxis(axisElem.asString())
        } catch (unknownAxis) {
            axis = AestheticAxis.CONSISTENCY
        }
    }
    return new JudgeFinding(
        id,
        axis,
        parseSeverity(elem),
        stringField(elem, "rule", ""),
        stringField(elem, "observed", ""),
        stringField(elem, "expected", ""),
        directive
    )
}

function parseSeverity(elem: jsonx.JsonElement): AestheticSeverity {
    const text = stringField(elem, "severity", "info")
    if (text === "gate") return AestheticSeverity.GATE
    if (text === "warn") return AestheticSeverity.WARN
    return AestheticSeverity.INFO
}

function stringField(elem: jsonx.JsonElement, name: string, fallback: string): string {
    const value = elem.tryGetElement(name)
    if (value === undefined || value.jsonType !== jsonx.JsonType.JsonString) return fallback
    return value.asString()
}

/** >1 means a 1..5 anchor; <=1 is already normalized. */
function normalizeAnchor(raw: double): double {
    let value = raw
    if (raw > 1.0) {
        value = (raw - 1.0) / 4.0
    }
    if (value < 0.0) return 0.0
    if (value > 1.0) return 1.0
    return value
}

function stripJsonFences(content: string): string {
    const trimmed = content.trim()
    if (trimmed.startsWith("```")) {
        const firstNewline = trimmed.indexOf("\n")
        if (firstNewline > 0) {
            const withoutOpen = trimmed.substring(firstNewline + 1)
            const closeFence = withoutOpen.lastIndexOf("```")
            if (closeFence >= 0) {
                return withoutOpen.substring(0, closeFence).trim()
            }
            return withoutOpen.trim()
        }
    }
    return trimmed
}

export function parsePairwiseVerdict(content: string, orderSwapped: boolean): PairwiseVerdict {
    const root = JSON.parseJsonElement(stripJsonFences(content))
    if (root.jsonType !== jsonx.JsonType.JsonObject) {
        throw new Error("pairwise response is not a JSON object")
    }
    const winnerElem = root.tryGetElement("winner")
    let winner = "tie"
    if (winnerElem !== undefined && winnerElem.jsonType === jsonx.JsonType.JsonString) {
        const text = winnerElem.asString()
        if (text === "a" || text === "b") {
            winner = text
        }
    }
    // The model labels by presentation order (A = first image); remap to the
    // caller's logical a/b when we swapped the order for the bias check.
    if (orderSwapped && winner === "a") {
        winner = "b"
    } else if (orderSwapped && winner === "b") {
        winner = "a"
    }
    return new PairwiseVerdict(winner, stringField(root, "reason", ""), orderSwapped)
}
