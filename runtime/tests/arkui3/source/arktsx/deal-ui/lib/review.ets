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

// What a review of a view file found.
//
// The reviewer itself is the demo's (`demo/program-review.ets`) — it needs the
// LLM client, and this module has no business holding one. Reading the reply is
// here because it is pure, and because it sits beside the mechanical checker in
// [check.ets]: both answer "what is wrong with this file", one by walking it and
// one by judging a model's answer about it.

/** One judged fault. Mirrors CheckFinding, so the two lists merge. */
export class ReviewFinding {
    readonly severity: string
    readonly message: string

    constructor(severity: string, message: string) {
        this.severity = severity
        this.message = message
    }
}

/**
 * Read the findings out of a reviewer's reply.
 *
 * The array is located first, so the fences and prose a model adds anyway do not
 * defeat it, and then parsed as JSON rather than scanned: a message is free text,
 * and one holding a comma, a brace or a quoted word would have broken the split
 * this used to do. Strict about the shape — an entry that is not an object with
 * both fields is dropped rather than reported as a fault with no content.
 */
export function parseFindings(reply: string): ReviewFinding[] {
    const findings: ReviewFinding[] = []
    const open = reply.indexOf("[")
    const close = reply.lastIndexOf("]")
    if (open < 0 || close <= open) {
        return findings
    }
    let parsed: jsonx.JsonElement
    try {
        parsed = JSON.parseJsonElement(reply.substring(open, close + 1))
    } catch (invalid) {
        console.error("[deal-ui] review: the reply is not JSON (" + invalid.message + ")")
        return findings
    }
    if (parsed.jsonType !== jsonx.JsonType.JsonArray) {
        return findings
    }
    const entries = parsed.asArray()
    for (let i = 0; i < entries.length; i++) {
        const entry = entries[i]
        if (entry.jsonType !== jsonx.JsonType.JsonObject) {
            continue
        }
        const severity = entry.tryGetElement("severity")?.tryAsString() ?? ""
        const message = entry.tryGetElement("message")?.tryAsString() ?? ""
        if (severity.length === 0 || message.length === 0) {
            continue
        }
        findings.push(new ReviewFinding(severity, message))
    }
    return findings
}
