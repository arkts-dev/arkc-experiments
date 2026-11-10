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
 * DumpHandle — a parsed, already-normalized screen dump.
 *
 * Parsing goes through the framework's flattenDump (schema check +
 * quirk normalization in one place). A DumpHandle is immutable; the
 * session layer takes a fresh one per frame.
 */

import { NodeSummary, SelectorFilter, flattenDump, matchNode, queryDump } from "arktsx.ui"

export class DumpHandle {
    private readonly nodes: NodeSummary[]

    private constructor(nodes: NodeSummary[]) {
        this.nodes = nodes
    }

    /** Parse a dump JSON string; throws when the schema version is not supported. */
    static parse(dumpJson: string): DumpHandle {
        return new DumpHandle(flattenDump(dumpJson))
    }

    /** All normalized nodes in document order. */
    all(): NodeSummary[] {
        return this.nodes
    }

    /** Nodes matching the filter, in document order. */
    matches(filter: SelectorFilter): NodeSummary[] {
        const out: NodeSummary[] = []
        for (let i: int = 0; i < this.nodes.length; i++) {
            const node = this.nodes[i]
            if (matchNode(filter, node)) {
                out.push(node)
            }
        }
        return out
    }

    count(filter: SelectorFilter): int {
        return this.matches(filter).length
    }

    first(filter: SelectorFilter): NodeSummary | undefined {
        const matches = this.matches(filter)
        return matches.length > 0 ? matches[0] : undefined
    }

    nodeCount(): int {
        return this.nodes.length
    }
}

/**
 * Stable fingerprint for a node within one dump: testId|type|text|x,y,w,h.
 * Dump node ids ("n_<id>") are unstable across runs — never use them;
 * refs are for correlating a node across consecutive DumpHandles and
 * for failure reports.
 */
export function nodeRef(node: NodeSummary): string {
    return `${node.testId}|${node.type}|${node.text}|` +
        `${node.bounds.x},${node.bounds.y},${node.bounds.width},${node.bounds.height}`
}

/** Query a raw dump string directly when no DumpHandle is at hand. */
export function queryDumpNodes(dumpJson: string, filter: SelectorFilter): NodeSummary[] {
    return queryDump(dumpJson, filter)
}
