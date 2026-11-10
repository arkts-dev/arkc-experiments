/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
 * App-wide monotonic version of the semantic tree content.
 *
 * Every site that changes an input the SemanticDrawer reads (ComponentInfo
 * data, text content, tree structure, node bounds, onClick/clippable style)
 * bumps the version via markDirty(). Each AccessibilityBridge remembers the
 * version it last serialized and re-walks the tree only when the version has
 * moved — a shared version (instead of a cleared flag) keeps multi-window
 * setups correct, where several bridges drain the same marks.
 *
 * Over-marking is safe (one redundant tree walk); under-marking leaves the
 * native a11y cache stale, so the mark sites err on the conservative side.
 */
export class SemanticsDirtyTracker {
    private static instance: SemanticsDirtyTracker | undefined = undefined

    static current(): SemanticsDirtyTracker {
        if (SemanticsDirtyTracker.instance === undefined) {
            SemanticsDirtyTracker.instance = new SemanticsDirtyTracker()
        }
        return SemanticsDirtyTracker.instance!
    }

    private versionValue: int = 0

    get version(): int {
        return this.versionValue
    }

    markDirty(): void {
        this.versionValue++
    }
}
