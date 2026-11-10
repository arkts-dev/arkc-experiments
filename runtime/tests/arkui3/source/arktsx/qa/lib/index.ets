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
 * @arktsx/qa — UI QA toolkit over the versioned screen dump.
 *
 * Low-level test primitives come from @koalaui/harness (suite/test/Assert);
 * selector matching and dump normalization live in the framework
 * (arktsx.ui testing/selectors.ets) so the query command and grasp share one
 * implementation. This package adds the fluent API, auto-wait,
 * expectations, the spec runner, and reporting.
 */

/** Version of the @arktsx/qa package. */
export const QA_VERSION: string = "0.0.1"

// Selector types + engine (framework side, re-exported for one-stop imports)
export {
    BoundsMode,
    DUMP_SCHEMA_VERSION,
    NodeSummary,
    SelectorFilter,
    SelectorKind,
    SelectorRect,
    dumpRootVersion,
    flattenDump,
    matchNode,
    parseSelector,
    queryDump,
    queryResultJson,
    selectorFromJson,
    selectorToJson,
} from "arktsx.ui"

export * from "./jsonx-utils"
export * from "./selector"
export * from "./dump"
export * from "./observe"
export * from "./session"
export * from "./wait"
export * from "./locator"
export * from "./expect"
export * from "./spec"
export * from "./runner"
export * from "./backend-headless"
export * from "./grasp"
export * from "./golden"
export * from "./report"
export * from "./perf"
export * from "./cli"
