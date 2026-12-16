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
 * Observe — the live screen, read from inside the running app.
 *
 * It exposes as one call what otherwise needs `ComponentHierarchyDumper`,
 * `getRootNode()` and the dump schema to be known — the convenience
 * Self_Improving_Runtime §8 names, for an app that reports on itself rather than
 * being inspected from outside.
 *
 * Two reading styles, deliberately kept apart. They share the *normalizer*
 * (`DumpHandle`) and nothing else — in particular they do **not** walk the tree
 * the same way, so the nodes they report are not interchangeable:
 *
 *  - `Observe.screen(context)` is **synchronous**, and reads the live root the
 *    app already holds through `ComponentHierarchyDumper.dumpHierarchy` — the
 *    heuristic walker. Its nodes are named by `getComponentTypeName(kind)`.
 *  - `QaSession.dumpNow()` is **asynchronous**, advances one frame, and reads
 *    the frame's captured semantics (`captureSemantics: true` →
 *    `dumpHierarchyWithSemantics`). Its nodes carry SemanticDrawer roles.
 *
 * So a census taken through `Observe` is not comparable with a selector reading
 * taken through `QaSession`, and a caller that wants to compare readings across
 * app versions should take both through the same one. Upgrading this to the
 * semantic walker is scheduled in [[Agentic_Toolbox_Roadmap]]; it needs a
 * synchronous semantics accessor on `ApplicationContext`, which does not exist
 * yet.
 */

import { ApplicationContext, ComponentHierarchyDumper } from "arktsx.ui"
import { DumpHandle } from "./dump"

export class Observe {
    /**
     * The screen as it stands, normalized and queryable.
     *
     * `undefined` when the window has no root yet — before the first
     * composition, or after it is torn down. A caller has to handle that state
     * anyway: a screen that has not been composed has nothing to report, and
     * saying so is not the same as reporting an empty screen.
     *
     * **Call it outside a render pass** — from an event handler, a dispatcher
     * callback, or a test — never while the frame it describes is being built.
     * The root node is a computable state, and reading it during a frame
     * recaches the root's own scope from inside that computation; the runtime
     * refuses with `child node is not expected here`, naming a node rather than
     * a cause. Sample when the reading is wanted and render the sample.
     */
    static screen(context: ApplicationContext, includeInvisible: boolean = false): DumpHandle | undefined {
        const root = context.getRootNode()
        if (root === undefined) {
            return undefined
        }
        const node = root.value
        // @SuppressWarnings("constant-condition")
        if (node === undefined) {
            return undefined
        }
        return DumpHandle.parse(ComponentHierarchyDumper.dumpHierarchy(node, includeInvisible))
    }
}
