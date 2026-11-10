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

// Ask a text model for a `.dealui` file built from an app idea, streaming the
// source into the player's code field as it arrives. The authoring rules live
// in dealui-skill.ets; this module owns only the request.

import { ApplicationContext } from "arktsx.ui"
import { DeepseekOptions, DeepSeekClient } from "arktsx.llm"
import { dealuiRepairPrompt, dealuiUserPrompt, extractDealuiSource } from "./dealui-skill"

/** Ceiling on one reply. */
const MAX_TOKENS: int = 8192
/** How many times a rejected file is handed back for correction. */
const MAX_REPAIRS: int = 2

/**
 * What the caller's parser said about a candidate file: "" when it accepts,
 * otherwise the message to hand back to the model.
 */
export type SourceCheck = (source: string) => string

/**
 * Stream a generated view, repairing it while the parser rejects it.
 *
 * `onDelta` receives the source as written so far — the underlying client
 * reports the *whole* reply on every chunk, so this is an assignment, never an
 * append. `onDone` receives the accepted source; `onError` a message. Exactly
 * one of the two runs, on the dispatcher.
 */
export function generateDealui(
    app: ApplicationContext,
    model: string,
    apiKey: string,
    endpoint: string,
    idea: string,
    onDelta: (sourceSoFar: string) => void,
    check: SourceCheck,
    onDone: (source: string) => void,
    onError: (message: string) => void
): void {
    if (idea.trim().length === 0) {
        onError("Describe the app first.")
        return
    }
    if (apiKey.length === 0) {
        onError("No API key: set one in Settings.")
        return
    }

    const options = new DeepseekOptions(apiKey, chatCompletionsUrl(endpoint))
    options.model = model
    options.maxTokens = MAX_TOKENS
    // Code wants a low temperature; the default 0.7 wanders.
    options.temperature = 0.2
    // The SSE reader yields `content` only, so a thinking phase would leave the
    // field empty until the model finished. "none" streams the answer itself.
    options.reasoningEffort = "none"
    const client = new DeepSeekClient(app.getHttpClient(), options)

    app.getDispatcher().setTimeoutAsync(async (): Promise<void> => {
        try {
            let prompt = dealuiUserPrompt(idea)
            let source = ""
            for (let attempt = 0; attempt <= MAX_REPAIRS; attempt++) {
                const reply = await client.sendMessage(prompt, true, onDelta)
                console.log("[deal-ui] generate: reply " + attempt.toString() + "\n--- reply ---\n" + reply + "\n--- end ---")
                source = extractDealuiSource(reply)
                if (source.length === 0) {
                    onError("The model returned nothing.")
                    return
                }
                const problem = check(source)
                if (problem.length === 0) {
                    // Default mode: a fresh program is handed back exactly as
                    // written — the renderer draws it in the plain blue theme,
                    // ignoring theming. The improvement pass is what later wraps
                    // it in a topic-seeded `ui.Theme` (see program-review.ets).
                    onDone(source)
                    return
                }
                // Hand the file and the parser's own words back: a model fixes
                // its output far more reliably from the real message than from
                // a restatement of the rules.
                console.log("[deal-ui] generate: rejected on attempt " + attempt.toString() +
                    " (" + problem + ")\n--- rejected source ---\n" + source + "\n--- end ---")
                prompt = dealuiRepairPrompt(idea, source, problem)
            }
            console.log("[deal-ui] generate: giving up\n--- final source ---\n" + source + "\n--- end ---")
            onError("Still not valid after " + (MAX_REPAIRS + 1).toString() + " attempts: " + check(source))
        } catch (e) {
            onError(e.message)
        } finally {
            client.shutdown()
        }
    }, 0)
}


/** Join a base URL (or a full route) with the chat-completions path. */
/** Join a base URL (or a full route) with the chat-completions path. */
export function chatCompletionsUrl(endpoint: string): string {
    let base = endpoint.trim()
    while (base.length > 0 && base.charCodeAt(base.length - 1) === 47) { // '/'
        base = base.substring(0, base.length - 1)
    }
    if (base.length === 0) {
        return base
    }
    if (base.endsWith("/chat/completions")) {
        return base
    }
    return base + "/v1/chat/completions"
}

/** The turn that asks for an app idea to offer in the prompt field. */
const IDEA_PROMPT =
    "Suggest one app idea for a phone-sized DEAL UI screen. One line, under twelve words, " +
    "a concrete domain and the job it does — for example \"a plant watering schedule with days until next water\". " +
    "No quotes, no numbering, no explanation. Output the idea only."

/** Asked when the prompt already has text: finish the thought, don't replace it. */
function ideaContinuationPrompt(seed: string): string {
    return "Continue this app idea for a phone-sized DEAL UI screen into one complete line. " +
        "Keep what is there, add what it is missing (the domain, and the job the screen does), " +
        "and stay under twenty words. Output the finished line only, no quotes, no explanation.\n\n" +
        seed
}

/**
 * Fill the prompt from the model: with `seed` empty it offers a whole idea, and
 * with a seed it finishes the one already typed — which is what Tab does in the
 * prompt field. Either way the field ends up with something you can generate.
 */
export function suggestAppIdea(
    app: ApplicationContext,
    model: string,
    apiKey: string,
    endpoint: string,
    seed: string,
    onIdea: (idea: string) => void,
    onError: (message: string) => void
): void {
    if (apiKey.length === 0) {
        onError("No API key: set one in Settings.")
        return
    }
    const options = new DeepseekOptions(apiKey, chatCompletionsUrl(endpoint))
    options.model = model
    options.maxTokens = 200
    options.temperature = seed.trim().length > 0 ? 0.6 : 1.0
    options.reasoningEffort = "none"
    const client = new DeepSeekClient(app.getHttpClient(), options)

    app.getDispatcher().setTimeoutAsync(async (): Promise<void> => {
        try {
            const prompt = seed.trim().length > 0 ? ideaContinuationPrompt(seed) : IDEA_PROMPT
            const reply = await client.sendMessage(prompt, false)
            const idea = reply.trim().replaceAll("\"", "").replaceAll("\n", " ")
            if (idea.length === 0) {
                onError("The model returned nothing.")
                return
            }
            onIdea(idea)
        } catch (e) {
            onError(e.message)
        } finally {
            client.shutdown()
        }
    }, 0)
}
