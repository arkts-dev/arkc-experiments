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

import { assert } from 'debug'
import { findNamedState, getCurrentStateManager } from "arkui.incremental.runtime"
import { ComponentNode } from "../components/component"
import { LayoutViolation, describeNode, describeNodeForReport, reportLabelOf, debugNodeContext } from "./layoutViolation"

const LAYOUT_VIOLATIONS = "ohos.arkui3.layout.violations"

/**
 * Violations collected by the last validation pass, for a debug widget that
 * draws warning messages over the UI. Each concrete [LayoutViolation] carries a
 * window-coordinate [LayoutViolation.rect] via its subclass when one applies.
 */
export function debugLayoutViolations(): ReadonlyArray<LayoutViolation> {
    return findNamedState<Array<LayoutViolation>>(LAYOUT_VIOLATIONS)?.value ?? new Array<LayoutViolation>()
}

/**
 * Validates the final geometry of the tree rooted at [root]: every node
 * describes its own violations and those of its children (see
 * [ComponentNode.debugDescribeLayoutViolations]). Call after
 * measure/layout/updateGlobals so positions are final. Debug-only: the call
 * sites wrap it in assert() so release builds erase it.
 */
export function debugValidateLayoutTree(root: ComponentNode): void {
    const violations = new Array<LayoutViolation>()
    const nodes = new Map<long, ComponentNode>()
    collectViolations(root, violations, nodes)
    publishViolations(violations, nodes)
}

/**
 * Layout problems of a single node as one-line summaries, for the grasp
 * component hierarchy (SemanticDrawer calls this per node). Invisible nodes
 * and scrolled-out children are skipped by the node/layout itself; text-fit
 * self-disables in release builds (intrinsic size is recorded only in debug).
 */
export function debugLayoutProblemsOf(node: ComponentNode): string[] {
    const violations = node.debugDescribeLayoutViolations()
    const summaries = new Array<string>()
    for (const violation of violations) {
        summaries.push(violation.summary)
    }
    return summaries
}

/**
 * Layout problems of the subtree rooted at [root], as reports a consumer
 * *outside* this process can act on — the smarty orchestrator folds them into
 * the prompt that regenerates the UI which produced them.
 *
 * [debugLayoutProblemsOf] returns the framework's own summaries, which identify
 * nodes by internal id (`#819`) — meaningless to a reader that did not build
 * the tree. Each report here appends the identity of the offending component
 * ([describeNodeForReport]: component name, the `a2uiId` it renders, and the
 * named components above it), so the consumer can map the problem back to the
 * component it authored.
 *
 * The walk mirrors the debug validation pass: every visible node describes its
 * own constraint violations plus those of its direct children, so violations
 * are deduplicated by identity. Reading nothing global, it works wherever the
 * caller holds the root — call it when a layout has settled, not per frame.
 */
export function layoutProblemsReport(root: ComponentNode): string[] {
    const nodes = new Map<long, ComponentNode>()
    indexSubtree(root, nodes)
    const reports = new Array<string>()
    const seen = new Set<string>()
    nodes.forEach((node: ComponentNode): void => {
        for (const violation of node.debugDescribeLayoutViolations()) {
            const identity = violation.identity()
            if (seen.has(identity)) continue
            seen.add(identity)
            reports.push(describeViolationForReport(violation, nodes))
        }
    })
    return reports
}

function indexSubtree(node: ComponentNode, nodes: Map<long, ComponentNode>): void {
    if (!node.style.visible) return
    nodes.set(node.id, node)
    for (const child of node.components) {
        indexSubtree(child, nodes)
    }
}

function describeViolationForReport(violation: LayoutViolation, nodes: Map<long, ComponentNode>): string {
    // A violation's subject can be a child of the node that reported it (sibling
    // overlap names the pair, child-out-of-bounds names the child) — the map is
    // what resolves those ids to the nodes they identify.
    const subject = nodes.get(violation.nodeId)
    if (subject === undefined) return violation.summary
    return `${violation.summary} [${describeNodeForReport(subject)}]`
}

function collectViolations(node: ComponentNode, violations: Array<LayoutViolation>,
    nodes: Map<long, ComponentNode>): void {
    nodes.set(node.id, node)
    assert(() => {
        // Throw inside the thunk: keeps the message lazy and lets it carry the
        // full node context only when the invariant actually breaks.
        if (!isSaneBox(node)) {
            throw new Error(`node ${describeNode(node)} has invalid box ` +
                `${node.boxWidth}x${node.boxHeight}\n${debugNodeContext(node)}`)
        }
        return true
    })
    for (const violation of node.debugDescribeLayoutViolations()) {
        violations.push(violation)
    }
    for (const child of node.components) {
        if (child.style.visible) collectViolations(child, violations, nodes)
    }
}

/**
 * Dedupe key for console reporting: the violation kind (the part of its
 * identity before `|`, e.g. `constraint`, `out-of-bounds`) plus *which component*
 * it is about — name and a2uiId, deliberately without the node's box. Stable
 * across re-renders, where the node id is not, and across relayouts, where the
 * box is not: a ticker whose text resizes every frame must not read as a new
 * violation on every frame.
 */
function violationLogKey(violation: LayoutViolation, nodes: Map<long, ComponentNode>): string {
    const identity = violation.identity()
    const separator = identity.indexOf("|")
    const kind = separator > 0 ? identity.substring(0, separator) : identity
    const node = nodes.get(violation.nodeId)
    if (node === undefined) return `${kind}|${violation.nodeId}`
    return `${kind}|${reportLabelOf(node)}`
}

function isSaneBox(node: ComponentNode): boolean {
    return isFinite(node.boxWidth) && node.boxWidth >= 0 &&
        isFinite(node.boxHeight) && node.boxHeight >= 0
}

function publishViolations(violations: Array<LayoutViolation>, nodes: Map<long, ComponentNode>): void {
    try {
        let state = findNamedState<Array<LayoutViolation>>(LAYOUT_VIOLATIONS)
        // @SuppressWarnings("implicit-truthiness")
        if (!state) {
            // seeded empty: seeding with the current pass would make the
            // change detection below skip the very first publish
            state = getCurrentStateManager().namedState<Array<LayoutViolation>>(
                LAYOUT_VIOLATIONS, () => new Array<LayoutViolation>(), true)
        }
        const previous = state.value
        // Avoid marking the state (and its subscribers) dirty when nothing changed.
        if (sameSet(previous, violations)) return
        const loggedKeys = violationReports.startPass()
        for (const violation of violations) {
            const key = violationLogKey(violation, nodes)
            violationReports.record(key)
            if (loggedKeys.has(key)) continue
            // The ancestry context is kilobytes of strings, so it is built only
            // once the decision to print has been made — the dedupe itself must
            // stay cheap, it runs per violation per pass.
            let context = ""
            const node = nodes.get(violation.nodeId)
            if (node !== undefined) context = `\n${debugNodeContext(node)}`
            console.error(`[LAYOUT_ERROR] ${violation.summary}${context}`)
        }
        state.value = violations
        publishFailureLogged = false
    } catch (e) {
        // Updating the state may be rejected when the state manager is frozen
        // during the draw phase; only the widget channel is lost then,
        // console reporting above already covered this pass. This path can
        // hit every frame while frozen, so log once per episode only.
        if (!publishFailureLogged) {
            publishFailureLogged = true
            console.error(`[LAYOUT_ERROR] cannot publish violations state: ${e}`)
        }
    }
}

let publishFailureLogged = false

/**
 * Which violations have already been reported, so an overflowing slide is
 * logged once instead of on every pass that observes it.
 *
 * Compared per pass against the *previous* pass, which is why it is state here
 * rather than the published named state: that one is resolved per pass and does
 * not reliably survive from one frame to the next. Kept on an instance rather
 * than as module-level mutable state — the rule against module globals is the
 * reason this is a class.
 */
class ViolationReportLog {
    private reported: Set<string> = new Set<string>()

    /** Begin a pass; returns the keys the previous pass reported. */
    startPass(): Set<string> {
        const previous = this.reported
        this.reported = new Set<string>()
        return previous
    }

    record(key: string): void {
        this.reported.add(key)
    }
}

const violationReports = new ViolationReportLog()

/** Identity keys of a violation collection, for O(V) membership instead of pairwise scans. */
function violationKeys(violations: ReadonlyArray<LayoutViolation>): Set<string> {
    const keys = new Set<string>()
    for (const violation of violations) keys.add(violation.identity())
    return keys
}

/**
 * Two collections describe the same set of violations. Comparison is by
 * violation identity (kind + subject nodes) only, so a violation that
 * merely moves or changes size across a relayout does not count as a change.
 */
function sameSet(previous: ReadonlyArray<LayoutViolation>, current: ReadonlyArray<LayoutViolation>): boolean {
    if (previous.length != current.length) return false
    const previousKeys = violationKeys(previous)
    for (const violation of current) {
        if (!previousKeys.has(violation.identity())) return false
    }
    return true
}
