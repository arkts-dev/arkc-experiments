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

// A model-driven review of a view file, run beside the aesthetics cascade.
//
// It exists for what the mechanical checker in lib/check.ets cannot decide. That
// pass answers questions with a definite answer — is this action implemented, is
// this field ever written — and answers them for free. This one is for the
// questions that need judgement: can the app undo what it adds, do two controls
// do the same thing, does the screen express the idea it was asked for, does a
// transition leave the state in a shape the views cannot read.
//
// Deliberately narrow: it is handed the file and the idea, and asked only for
// faults of that kind. A reviewer told to "find problems" with valid code
// invents structural ones the checker already knows the answer to.

import { ApplicationContext } from "arktsx.ui"
import { DeepseekOptions, DeepSeekClient } from "arktsx.llm"
import { ReviewFinding, parseFindings } from "../lib/review"
import { chatCompletionsUrl } from "./dealui-generate"
import { extractDealuiSource } from "./dealui-skill"
import { goodSeedOf, topicAccentOf, wrapRootWithTheme } from "../lib/index"

// Re-exported so a caller that already reaches for the reviewer finds the shape
// of its answer here too.
export { ReviewFinding }

/** What the reviewer is, and what it is not. */
const REVIEW_SYSTEM = `You review a DEAL UI view file for faults of judgement, not of syntax.

The file has already been parsed, rendered and checked mechanically. Do not
report: syntax errors, unknown components, actions implemented elsewhere, fields
nothing initialises, or anything a compiler would catch. Those are answered.

Report only faults of this kind:
  - The app cannot undo what it does: it adds but never removes, or sets but
    never clears.
  - Two controls do the same thing, or one is a duplicate of another.
  - An action leaves the state in a shape the views cannot read, or updates a
    counter in a way that will drift from the list it counts.
  - A screen cannot express what it is for: no way to see the thing it manages,
    no way to act on one row, a figure shown with no way to change it.
  - A rule of the language is broken in spirit: a value hardcoded that the app
    pretended to compute, an input replaced by preset buttons.

Answer with a JSON array and nothing else. No prose, no fences:
[{"severity": "error", "message": "one sentence, naming the control or field"}]
Use "error" for a fault that makes the app fail its purpose, "warning" for a
rough edge. An empty array is a valid and expected answer: most files are fine,
and inventing a finding to seem useful is worse than reporting none.`

function reviewPrompt(idea: string, source: string): string {
    return REVIEW_SYSTEM +
        "\n\n--- what the app was asked for ---\n" + (idea.length > 0 ? idea : "(not recorded)") +
        "\n\n--- the file ---\n" + source + "\n--- end of file ---\n\nReturn the JSON array now."
}

/**
 * Review a rendered view. Findings arrive on the dispatcher; an unparseable
 * reply is reported through `onError` rather than guessed at.
 */
export function reviewGeneratedProgram(
    app: ApplicationContext,
    model: string,
    apiKey: string,
    endpoint: string,
    idea: string,
    source: string,
    onDone: (findings: ReviewFinding[]) => void,
    onError: (message: string) => void
): void {
    if (apiKey.length === 0 || source.length === 0) {
        onDone([])
        return
    }
    const options = new DeepseekOptions(apiKey, chatCompletionsUrl(endpoint))
    options.model = model
    options.maxTokens = 2048
    // Judgement, not invention: a low temperature keeps the reviewer from
    // producing plausible-sounding faults that are not in the file.
    options.temperature = 0.1
    options.reasoningEffort = "none"
    const client = new DeepSeekClient(app.getHttpClient(), options)

    app.getDispatcher().setTimeoutAsync(async (): Promise<void> => {
        try {
            const reply = await client.sendMessage(reviewPrompt(idea, source), false)
            onDone(parseFindings(reply))
        } catch (e) {
            onError(e.message)
        } finally {
            client.shutdown()
        }
    }, 0)
}

/** The turn that asks for the faults to be fixed. */
/**
 * The rewrite prompt. `critique` is assembled from two independent readings of
 * the same view — what the source says, and what the rendered screen actually
 * looks like — because they fail in different ways and neither sees the other's
 * faults. A layout that never settles is invisible in the source text.
 */
/**
 * The one restyle move the improve turn adds on top of the faults it fixes. The
 * renderer supports it but the reviewer does not look for it, so the prompt
 * names it outright rather than hoping the model reaches for it. (The theme is
 * not one of these: the pipeline seeds it from the app's topic itself.)
 */
const RESTYLE_INSTRUCTION: string =
    "\n\nWhile you are in there, restyle the screen with the capability the " +
    "renderer supports, so the corrected view reads as designed rather than patched:\n" +
    "  - Highlight with a card kind: give each card its Material 3 surface with a kind " +
    "prop, ui.Card(kind: \"...\"). The kinds are \"elevated\" (the default floating " +
    "surface; leave it off), \"filled\" (a flat recessed surface), \"outlined\" (a " +
    "hairline border), \"primary\", \"secondary\" and \"tertiary\" (tonal fills from the " +
    "accent), and \"inverse\" (a dark card with light text). Prefer the tonal kinds " +
    "when the screen has two or more cards: \"primary\" or \"inverse\" on the one card " +
    "the screen leads with, \"secondary\" on the next most important, \"tertiary\" on a " +
    "supporting card, and only the remaining cards quiet (\"elevated\", \"filled\" or " +
    "\"outlined\"). Never give every card a kind."

function improvePrompt(idea: string, source: string, critique: string): string {
    return REVIEW_SYSTEM +
        "\n\n--- what the app was asked for ---\n" + (idea.length > 0 ? idea : "(not recorded)") +
        "\n\n--- the file ---\n" + source + "\n--- end of file ---" +
        "\n\nTwo independent reviews of that view found these faults. The first read the " +
        "source; the second measured the screen it actually renders, including a vision model " +
        "looking at the picture. Where they disagree, the measured one is what a person sees:" +
        "\n\n" + critique +
        "\n\nFix exactly these, and add the restyle below. Change nothing else: the file " +
        "parses, and a rewrite of the parts that are already right is a regression, not an " +
        "improvement." +
        RESTYLE_INSTRUCTION +
        "\n\nReturn the file's source only, no explanation, no fences."
}

/** The source review as critique lines, in the same shape the cascade uses. */
export function findingsToCritique(findings: ReviewFinding[]): string {
    let lines = ""
    for (let i = 0; i < findings.length; i++) {
        lines += "- (" + findings[i].severity + ") " + findings[i].message + "\n"
    }
    return lines
}

/** What the accent namer is asked to return: one saturated #RRGGBB, nothing else. */
const ACCENT_SYSTEM = `You name a Material 3 seed accent colour for an app idea.

Return one saturated colour as #RRGGBB. It should be the hue a person expects
for the domain (blue for a messaging or weather tool, green for a plant or
fitness app, and so on), saturated enough to read as a colour — never near-gray,
black or white.

Output only the hex code. No prose, no quotes, no fences.`

function accentPrompt(idea: string): string {
    return ACCENT_SYSTEM + "\n\n--- the app idea ---\n" + idea + "\n\nReturn the hex code now."
}

/**
 * Ask the model for the seed accent, validated before use: a reply that is not
 * a chromatic six-digit hex falls back to the keyword map, so the seed is never
 * worse than the deterministic one. A colour is cheap enough that it never fails
 * the improvement — a missing key, a network error and a bad reply all resolve
 * to `topicAccentOf(idea)`.
 *
 * Resolved inside the caller's own async turn (no nested dispatcher hop): it
 * returns a promise rather than scheduling its own `setTimeoutAsync`, so the
 * caller's `onDone` keeps firing on the same path it always did.
 */
export async function accentForIdea(
    app: ApplicationContext,
    model: string,
    apiKey: string,
    endpoint: string,
    idea: string
): Promise<string> {
    if (apiKey.length === 0) {
        return topicAccentOf(idea)
    }
    const options = new DeepseekOptions(apiKey, chatCompletionsUrl(endpoint))
    options.model = model
    options.maxTokens = 32
    options.temperature = 0.2
    options.reasoningEffort = "none"
    const client = new DeepSeekClient(app.getHttpClient(), options)
    try {
        const reply = await client.sendMessage(accentPrompt(idea), false)
        const seed = goodSeedOf(reply)
        if (seed.length > 0) {
            return seed
        }
        console.log("[deal-ui] accent: rejected \"" + reply.trim() + "\", using topic seed")
        return topicAccentOf(idea)
    } catch (e) {
        return topicAccentOf(idea)
    } finally {
        client.shutdown()
    }
}

/**
 * Ask for the reviewed faults to be corrected, streaming the result. The
 * corrected file goes through the same parse-and-repair door as a fresh
 * generation, so a fix that does not parse is handed back rather than rendered.
 */
export function improveDealui(
    app: ApplicationContext,
    model: string,
    apiKey: string,
    endpoint: string,
    idea: string,
    source: string,
    critique: string,
    onDelta: (sourceSoFar: string) => void,
    check: (source: string) => string,
    onDone: (source: string) => void,
    onError: (message: string) => void
): void {
    if (critique.length === 0) {
        onError("Nothing to improve: no fault was found in the source or the render.")
        return
    }
    if (apiKey.length === 0) {
        onError("No API key: set one in Settings.")
        return
    }
    const options = new DeepseekOptions(apiKey, chatCompletionsUrl(endpoint))
    options.model = model
    options.maxTokens = 8192
    options.temperature = 0.2
    options.reasoningEffort = "none"
    const client = new DeepSeekClient(app.getHttpClient(), options)
    const first = improvePrompt(idea, source, critique)
    console.log("[deal-ui] improve: original source\n--- original ---\n" + source + "\n--- end ---")

    app.getDispatcher().setTimeoutAsync(async (): Promise<void> => {
        try {
            let prompt = first
            let candidate = ""
            for (let attempt = 0; attempt < 3; attempt++) {
                const reply = await client.sendMessage(prompt, true, onDelta)
                candidate = extractDealuiSource(reply)
                if (candidate.length === 0) {
                    onError("The model returned nothing.")
                    return
                }
                const problem = check(candidate)
                if (problem.length === 0) {
                    // The improvement flow themes the view from the app's idea:
                    // the model names the accent (validated, falling back to the
                    // keyword seed), so the candidate lands on a seed that is
                    // never worse than the deterministic one.
                    const accent = await accentForIdea(app, model, apiKey, endpoint, idea)
                    onDone(wrapRootWithTheme(candidate, accent))
                    return
                }
                console.log("[deal-ui] improve: rejected, repairing (" + problem + ")")
                prompt = "This .dealui file failed to parse:\n\n" + problem +
                    "\n\nHere is the file:\n\n" + candidate +
                    "\n\nFix it and return the whole corrected file. Source only."
            }
            onError("Still not valid after 3 attempts: " + check(candidate))
        } catch (e) {
            onError(e.message)
        } finally {
            client.shutdown()
        }
    }, 0)
}

