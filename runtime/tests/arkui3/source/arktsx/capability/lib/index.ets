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

export { ExtensionError } from "./errors"
export { ValueType, parseValueType, typeName, pandasmType } from "./types"
export { ModuleAst, Expr, ExprKind, Stmt, StmtKind, Param, FunctionDecl, ExternDecl } from "./ast"
export { Lexer, Token, TokenKind } from "./lexer"
export { parseExtension } from "./parser"
export { AST_FORMAT_VERSION, moduleAstFromJson, moduleAstToJson, looksLikeAstJson } from "./astjson"
export { HostFunction, ExtensionHost } from "./host"
export { recordNameOfClass } from "./reflect"
export { extensionPrompt, extensionLanguageGuide } from "./prompt"
export { ExtensionModel, Proposal, ScriptedModel } from "./model"
export {
    CapabilityRegistry, AcquiredFeature, AcquisitionResult, AcquisitionFailure, CapabilityRestore,
} from "./registry"
export { AppCapabilities, CapabilityRecord, briefFailure } from "./app-capabilities"
export { ProgramCompiler, GeneratedProgram, floatLiteralText, escapeString } from "./codegen"
export {
    ExtensionGenerator, ExtensionStore, Extension, ExtensionArtifact, ExtensionSource,
    ExtensionTestCase, TestOutcome, SelfTestReport, runExtensionTests,
    recordNameFor, fnv1aHex8, ExtensionInput, detectInput, readExtensionModule, identifyExtensionText,
    ExtensionIdentity,
} from "./module"
