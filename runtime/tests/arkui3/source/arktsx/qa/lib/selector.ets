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
 * Fluent selector builders producing the framework's SelectorFilter.
 *
 * Matching itself lives in the framework (testing/selectors.ets) — the
 * single implementation shared by in-process code, the `query` command,
 * and the grasp channel. These builders only construct filters;
 * every filter they produce is serializable (selectorToJson) and
 * therefore portable across all channels. Arbitrary predicates
 * are deliberately NOT supported — they cannot cross a process
 * boundary.
 */

import { BoundsMode, SelectorFilter, SelectorKind, SelectorRect } from "arktsx.ui"

/** Match by the id attached with UseTestId / semantics().testId(). */
export function byTestId(testId: string): SelectorFilter {
    const filter: SelectorFilter = { kind: SelectorKind.TestId }
    filter.value = testId
    return filter
}

/**
 * Match by normalized role/type — the semantics role when present
 * ("button", "text"), the component kind otherwise. Disabled nodes
 * match their base role.
 */
export function byRole(role: string): SelectorFilter {
    const filter: SelectorFilter = { kind: SelectorKind.Role }
    filter.value = role
    return filter
}

/** Match by text content; substring by default, exact when exact = true. */
export function byText(text: string, exact: boolean = false): SelectorFilter {
    const filter: SelectorFilter = { kind: SelectorKind.Text }
    filter.value = text
    if (exact) {
        filter.exact = true
    }
    return filter
}

/** Match by geometry against a rect (default: node fully contained in rect). */
export function byBounds(rect: SelectorRect, mode: BoundsMode = BoundsMode.Contains): SelectorFilter {
    const filter: SelectorFilter = { kind: SelectorKind.Bounds }
    filter.rect = rect
    filter.boundsMode = mode
    return filter
}

export function byBoundsXY(x: int, y: int, width: int, height: int, mode: BoundsMode = BoundsMode.Contains): SelectorFilter {
    const rect: SelectorRect = { x: x, y: y, width: width, height: height }
    return byBounds(rect, mode)
}

/** Match nodes satisfying every filter. */
export function andSelect(...filters: SelectorFilter[]): SelectorFilter {
    const filter: SelectorFilter = { kind: SelectorKind.And }
    filter.children = filters
    return filter
}

/** Match nodes satisfying at least one filter. */
export function orSelect(...filters: SelectorFilter[]): SelectorFilter {
    const filter: SelectorFilter = { kind: SelectorKind.Or }
    filter.children = filters
    return filter
}

/** Invert a filter. */
export function notSelect(filter: SelectorFilter): SelectorFilter {
    const not: SelectorFilter = { kind: SelectorKind.Not }
    not.children = [filter]
    return not
}
