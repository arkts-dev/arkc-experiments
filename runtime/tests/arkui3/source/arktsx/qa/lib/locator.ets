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
 * Locator — a selector bound to a session.
 *
 * Reads resolve against the next rendered frame (one dumpNow per call);
 * interactions (click/type) first wait for the selector to attach, then
 * inject at the node's current bounds center. All methods are async and
 * resolve on the app dispatcher, the same zone the harness runs in.
 */

import { NodeSummary, SelectorFilter, SelectorRect, selectorToJson } from "arktsx.ui"
import { QaSession } from "./session"
import { WaitState, waitFor } from "./wait"

/** Optional per-call overrides for locator reads and interactions. */
export interface LocatorOptions {
    // @SuppressWarnings("optional-interface-property")
    timeoutFrames?: int
}

export class Locator {
    readonly session: QaSession
    readonly filter: SelectorFilter

    constructor(session: QaSession, filter: SelectorFilter) {
        this.session = session
        this.filter = filter
    }

    /** Selector wire JSON — used in reports and failure records. */
    describe(): string {
        return selectorToJson(this.filter)
    }

    /** Wait for at least one match; throws QaWaitError on timeout. */
    async first(options?: LocatorOptions): Promise<NodeSummary> {
        const nodes = await waitFor(this.session, this.filter, {
            state: WaitState.Attached,
            timeoutFrames: options?.timeoutFrames,
            step: "locator.first",
        })
        return nodes[0]
    }

    /** All current matches (one frame read, no waiting). */
    async all(): Promise<NodeSummary[]> {
        const dump = await this.session.dumpNow()
        if (dump === undefined) {
            const empty: NodeSummary[] = []
            return empty
        }
        return dump.matches(this.filter)
    }

    /** Current match count (one frame read, no waiting). */
    async count(): Promise<int> {
        const matches = await this.all()
        return matches.length
    }

    async text(): Promise<string> {
        const node = await this.first()
        return node.text
    }

    async bounds(): Promise<SelectorRect> {
        const node = await this.first()
        return node.bounds
    }

    async isVisible(): Promise<boolean> {
        const matches = await this.all()
        return matches.some(m => m.visible)
    }

    async isEnabled(): Promise<boolean> {
        const matches = await this.all()
        return matches.length > 0 && matches[0].enabled
    }

    /** Click the first match's center; waits for the selector to attach. */
    async click(options?: LocatorOptions): Promise<NodeSummary> {
        const node = await this.first(options)
        const cx = node.bounds.x + node.bounds.width / 2
        const cy = node.bounds.y + node.bounds.height / 2
        this.session.click(cx, cy)
        return node
    }

    /**
     * Click the first match, then type into the focused component.
     * injectText is set-semantics (it replaces the component's text, like
     * Playwright fill) — to append, retype the full value.
     */
    async typeText(text: string, options?: LocatorOptions): Promise<NodeSummary> {
        const node = await this.click(options)
        this.session.typeText(text)
        return node
    }

    /** Click the first match, then press a key. */
    async pressKey(key: int, modifiers: int = 0, options?: LocatorOptions): Promise<NodeSummary> {
        const node = await this.click(options)
        this.session.pressKey(key, modifiers)
        return node
    }
}
