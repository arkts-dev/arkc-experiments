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

export * from "./ast"
export { DealUiSyntaxError } from "./errors"
export { parseDealUi, parseDealUiExpr } from "./parser"
export {
    ActionDispatcher,
    Env,
    PropKind,
    RenderNode,
    ResolvedProp,
    Value,
    ValueKind,
    evaluateExpression,
    evaluateProgram,
} from "./runtime"
export { BUILTIN_FUNCTIONS, isBuiltinFunction, builtinFunctionNames } from "./builtins"
export {
    DEAL_UI_SURFACE_ID,
    ComponentDescriptor,
    ComponentRegistry,
    DealUiRuntime,
    DealUiSurface,
    buildBuiltinRegistry,
    currentDealUiRuntime,
    provideDealUiRuntime,
    registerBuiltinComponents,
} from "./renderer"
export { DEFAULT_ICON_SIZE, resolveIconPath, unknownIconText } from "./icons"
export { applyBoxStyle, applyTextStyle, hasBoxKeys, hasTextKeys, parseColorOrUndefined, parseStyleProp } from "./style-hatch"
export {
    CheckFinding,
    CheckSeverity,
    checkViewProgram,
} from "./check"
export {
    applyViewAction,
    initialStateFrom,
} from "./logic"
export { DealCompiler, DealCompilerOptions, DealCompilation, CompiledAction, SkippedAction } from "./compile"
export { DealRuntime, scalarLength } from "./deal-runtime"
export { Checkpoint, PlaygroundVersions, sourceProblem } from "./versions"
export {
    ReviewFinding,
    parseFindings,
} from "./review"
export { DealUiTheme, DealUiDarkTheme, DealUiThemeColors, DealUiDarkColors, snapToThemeHue, themeFromAccent } from "./theme"
export { DEFAULT_TOPIC_ACCENT, SEED_MIN_CHROMA, goodSeedOf, parseSeedColor, topicAccentOf, wrapRootWithTheme } from "./topic"
