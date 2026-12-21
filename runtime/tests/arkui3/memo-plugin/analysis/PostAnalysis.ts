/*
 * Copyright (c) 2022-2025 Huawei Device Co., Ltd.
 * Modified for the ArkTS compiler integration.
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

import * as arkts from "@koalaui/libarkts"
import {
    canSkipProgram,
    functionHasFullBodyTransformation,
    functionIsEntry,
    GlobalMemoPluginContext,
    globalMemoPluginContextFromContext,
    isWrappableByDefault,
    MemoFunctionDescriptor,
    MemoFunctionKind,
    MemoPluginContext,
    memoPluginOptionsFromContext,
    NO_TRACK_FLAG,
    RuntimeNames,
    selectTrackableParams,
    TRACK_WRAP_FLAG,
    unwrapTsAsExpression,
} from "../common"
import { factory } from "../MemoFactory"
import {
    closestMemo,
    getDeclResolveGensym,
    hasBuilderAnnotation,
    isMemoizable,
    resolveType
} from "./utils"
import { ParamInfoBuilder } from "./ParamInfoBuilder"

// LEGACY The binding exposes an accessor group. Selecting the first accessor
// of the requested kind cannot distinguish overloaded setters.
type Access = "read" | "write"

function findScriptFunctionFromDecl(
    node: arkts.MethodDefinition | arkts.Identifier | arkts.ClassProperty | arkts.AstNode | undefined,
    access: Access,
): arkts.ScriptFunction | undefined {
    if (arkts.isMethodDefinition(node)) {
        if (access === "write") {
            if (node.isGetter) {
                return node.overloads.find(it => it.isSetter)?.function
            }
            return node.function
        }
        if (node.isSetter) {
            return node.overloads.find(it => !it.isSetter)?.function
        }
        return node.function
    }
    if (arkts.isIdentifier(node)) {
        const parent = node.parent
        if (arkts.isVariableDeclarator(parent)) {
            const init = parent.init
            if (arkts.isArrowFunctionExpression(init)) {
                return init.function
            }
            if (arkts.isIdentifier(init) || arkts.isMemberExpression(init)) {
                const decl = arkts.getDecl(init)
                if (isMemoizable(decl)) {
                    return findScriptFunctionFromDecl(decl, access)
                }
            }
        }
    }
    if (arkts.isClassProperty(node)) {
        const value = node.value
        if (arkts.isArrowFunctionExpression(value)) {
            return value.function
        }
        if (value) {
            const decl = getDeclResolveGensym(value)
            if (isMemoizable(decl)) {
                return findScriptFunctionFromDecl(decl, access)
            }
        }
    }
    return undefined
}

function findETSFunctionTypesFromDecl(
    node: arkts.MethodDefinition | arkts.ETSParameterExpression | arkts.ClassProperty | arkts.Identifier | arkts.AstNode | undefined,
    access: Access,
): arkts.ETSFunctionType[] {
    if (arkts.isMethodDefinition(node)) {
        if (access === "read") {
            if (node.isSetter) {
                return resolveType(node.overloads.find(it => !it.isSetter)?.function.returnTypeAnnotation)
            }
            if (node.isGetter) {
                return resolveType(node.function.returnTypeAnnotation)
            }
        }
    }
    if (arkts.isETSParameterExpression(node)) {
        return resolveType(node.typeAnnotation)
    }
    if (arkts.isClassProperty(node)) {
        return resolveType(node.typeAnnotation)
    }
    if (arkts.isIdentifier(node)) {
        const parent = node.parent
        if (arkts.isVariableDeclarator(parent)) {
            const init = parent.init
            if (arkts.isCallExpression(init)) {
                const callee = init.callee!
                const decl = getDeclResolveGensym(callee)
                const declFunction = findScriptFunctionFromDecl(decl, access)
                if (arkts.isScriptFunction(declFunction)) {
                    return resolveType(declFunction.returnTypeAnnotation)
                }
            }
            if (arkts.isIdentifier(init) || arkts.isMemberExpression(init)) {
                const decl = arkts.getDecl(init)
                if (isMemoizable(decl)) {
                    return findETSFunctionTypesFromDecl(decl, access)
                }
            }
            const fromGensym = arkts.resolveGensymVariableDeclaratorForDefaultParam(parent)
            if (fromGensym) {
                const decl = arkts.getDecl(fromGensym)
                if (isMemoizable(decl)) {
                    return findETSFunctionTypesFromDecl(decl, access)
                }
            }
        }
        return resolveType(node.typeAnnotation)
    }
    return []
}

function findDescriptor(context: GlobalMemoPluginContext, decl: arkts.AstNode, access: Access) {
    // LEGACY A declaration and its callable types may disagree on memo
    // annotations. The plugin gives the declaration priority.
    const fn = findScriptFunctionFromDecl(decl, access)
    if (fn) {
        const descriptor = context.getDescriptor(fn)
        if (descriptor) {
            return descriptor
        }
        const method = fn.parent?.parent
        if (arkts.isMethodDefinition(method) && method.isMethod) {
            const base = method.baseOverloadMethod
            if (arkts.isMethodDefinition(base)) {
                const inherited = context.getDescriptor(base.function)
                if (inherited) {
                    return inherited
                }
            }
        }
    }
    for (const type of findETSFunctionTypesFromDecl(decl, access)) {
        const descriptor = context.getDescriptor(type)
        if (descriptor) {
            return descriptor
        }
    }
    return undefined
}

function doMemoInference(
    globalMemoPluginContext: GlobalMemoPluginContext,
    memoPluginContext: MemoPluginContext,
    paramInfoBuilder: ParamInfoBuilder,
    inferenceInfo: (arkts.ETSFunctionType | undefined),
    arg: arkts.Expression,
) {
    if (!arkts.isArrowFunctionExpression(arg)) {
        return
    }
    // LEGACY Explicit annotations take precedence even when the expected
    // callback uses a different memo convention.
    if (globalMemoPluginContext.getDescriptor(arg.function)?.kind) {
        return
    }
    const inferredKind = inferenceInfo && globalMemoPluginContext.getDescriptor(inferenceInfo)?.kind
    if (inferredKind) {
        const newParamInfo = paramInfoBuilder.build(false, arg.function.getParamsCasted())
        memoPluginContext.registerScriptFunction(arg.function, inferredKind, newParamInfo)
    }
}

function descriptorFromCallee(
    globalMemoPluginContext: GlobalMemoPluginContext,
    memoPluginContext: MemoPluginContext,
    node: arkts.CallExpression,
    callee: arkts.Expression,
) {
    // Special case, when callee is lambda
    if (arkts.isArrowFunctionExpression(callee)) {
        return globalMemoPluginContext.getDescriptor(callee.function)
    }
    const decl = getDeclResolveGensym(callee)
    const internal = decl && globalMemoPluginContext.internals.get(decl.peer)
    if (internal && node.arguments.length === 0 && (arkts.isIdentifier(callee) ||
        (arkts.isMemberExpression(callee) && arkts.isIdentifier(callee.object) &&
            arkts.isImportNamespaceSpecifier(arkts.getDecl(callee.object))))) {
        (memoPluginContext.internalCalls ??= new Map()).set(node.peer, internal)
        return undefined
    }
    if (!isMemoizable(decl)) {
        return undefined
    }

    // LEGACY A generic builder property does not expose parameter annotations.
    // Apply the default wrapping rule to each argument.
    if ((arkts.isClassProperty(decl) && hasBuilderAnnotation(decl)) || (arkts.isMethodDefinition(decl) && hasBuilderAnnotation(decl.function))) {
        memoPluginContext.registerCallExpression(node, { kind: MemoFunctionKind.MEMO, enclosingKind: MemoFunctionKind.NONE, lambdaRange: -1, argumentsInfo:
            node.arguments.map((arg) => {
                return isWrappableByDefault(arg)
            })
        })
        return undefined
    }

    return findDescriptor(globalMemoPluginContext, decl, "read")
}

function markUpCallExpressions(
    globalMemoPluginContext: GlobalMemoPluginContext,
    memoPluginContext: MemoPluginContext,
    trackContentParam: boolean,
) {
    const paramInfoBuilder = new ParamInfoBuilder(trackContentParam)
    memoPluginContext.UnmarkedCallExpressions?.forEach((node: arkts.CallExpression) => {
        const callee = node.callee!
        const descriptor = descriptorFromCallee(globalMemoPluginContext, memoPluginContext, node, callee)
        if (!descriptor) {
            return
        }

        // This is about memo inference for lambdas
        node.arguments.forEach((arg, index) => {
            doMemoInference(
                globalMemoPluginContext,
                memoPluginContext,
                paramInfoBuilder,
                descriptor.memoInferenceInfo?.[index],
                arg,
            )
        })

        const kind = descriptor?.kind

        const argumentsToWrap: boolean[] = []
        if (kind && !functionIsEntry(kind)) {
            // This is about wrapping in compute
            argumentsToWrap.push(
                ...node.arguments.map((arg, index) => {
                    if (descriptor.paramsInfo!.flags[index] !== NO_TRACK_FLAG && isWrappableByDefault(arg)) {
                        return true
                    }
                    if (descriptor.paramsInfo!.flags[index] == TRACK_WRAP_FLAG) {
                        return true
                    }
                    return false
                })
            )
        }

        const parent = closestMemo(memoPluginContext, node)
        const parentDescriptor = parent ? memoPluginContext.ScriptFunctionDescriptors?.get(parent.peer) : undefined
        const wrapCount = argumentsToWrap.filter(it => it).length
        const lambdaCount = parentDescriptor ? parentDescriptor.lambdaCount+=wrapCount : -1
        const enclosingKind = parentDescriptor?.kind ?? MemoFunctionKind.NONE

        if (kind !== MemoFunctionKind.NONE) {
            memoPluginContext.registerCallExpression(node, { kind, enclosingKind, lambdaRange: lambdaCount, argumentsInfo: argumentsToWrap })
        }
    })
}

function markUpAssignmentExpressions(
    globalMemoPluginContext: GlobalMemoPluginContext,
    memoPluginContext: MemoPluginContext,
    trackContentParam: boolean,
) {
    const paramInfoBuilder = new ParamInfoBuilder(trackContentParam)
    memoPluginContext.UnmarkedAssignmentExpressions?.forEach((node: arkts.AssignmentExpression) => {
        const left = node.left!
        const right = node.right!
        const decl = getDeclResolveGensym(left)
        if (!isMemoizable(decl)) {
            return
        }

        const descriptor = findDescriptor(globalMemoPluginContext, decl, "write")
        if (!descriptor) {
            return
        }

        doMemoInference(
            globalMemoPluginContext,
            memoPluginContext,
            paramInfoBuilder,
            descriptor.memoInferenceInfo?.[0],
            unwrapTsAsExpression(right),
        )
        // LEGACY Direct lambda assignments also inherit the property annotation.
        if (descriptor.kind && arkts.isArrowFunctionExpression(right)) {
            const params = right.function.getParamsCasted()
            const paramsInfo = paramInfoBuilder.build(false, params)
            memoPluginContext.registerScriptFunction(right.function, descriptor.kind, paramsInfo)
        }
    })
}

function markUpProperties(
    globalMemoPluginContext: GlobalMemoPluginContext,
    memoPluginContext: MemoPluginContext,
    trackContentParam: boolean,
) {
    const paramInfoBuilder = new ParamInfoBuilder(trackContentParam)
    memoPluginContext.UnmarkedProperties?.forEach((property: arkts.Property) => {
        const decl = getDeclResolveGensym(property.key!)
        if (!isMemoizable(decl)) {
            return
        }

        const descriptor = findDescriptor(globalMemoPluginContext, decl, "write")
        if (!descriptor) {
            return
        }

        doMemoInference(
            globalMemoPluginContext,
            memoPluginContext,
            paramInfoBuilder,
            descriptor.memoInferenceInfo?.[0],
            unwrapTsAsExpression(property.value!),
        )
    })
}

function markUpParams(
    memoPluginContext: MemoPluginContext,
) {
    if (!memoPluginContext.ScriptFunctionDescriptors) {
        return
    }
    memoPluginContext.ScriptFunctionDescriptors.forEach((descriptor: MemoFunctionDescriptor, peer: arkts.KNativePointer) => {
        const node = new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION)
        const body = node.body
        if (!arkts.isBlockStatement(body)) {
            return
        }
        // Additionally register params with @memo annotation and default value
        let statementId = 0
        descriptor.paramsInfo.params.forEach((param: arkts.ETSParameterExpression) => {
            if (!param.ident?.name.startsWith(RuntimeNames.GENSYM)) {
                return
            }
            statementId++
            const typeAnnotation = param.ident.typeAnnotation!
            const descriptor = memoPluginContext.ETSFunctionTypeDescriptors?.get(typeAnnotation.peer)
            if (!descriptor) {
                return
            }
            const declaration = body.statements[statementId - 1]
            if (!arkts.isVariableDeclaration(declaration)) {
                return
            }
            const declarator = declaration.declarators[0]
            // LEGACY Defaults have already become conditional initializers.
            // A reference to an existing callback needs no new function entry.
            const id = declarator.id
            if (arkts.isIdentifier(id) && arkts.isETSFunctionType(id.typeAnnotation)) {
                memoPluginContext.registerETSFunctionType(id.typeAnnotation, descriptor.kind, descriptor.paramsInfo)
            }
            const init = declarator.init
            if (arkts.isConditionalExpression(init) && arkts.isArrowFunctionExpression(init.alternate)) {
                memoPluginContext.registerScriptFunction(init.alternate.function, descriptor.kind, descriptor.paramsInfo)
            }
        })
        if (!functionHasFullBodyTransformation(descriptor.kind)) {
            return
        }
        selectTrackableParams(descriptor.paramsInfo).forEach((it) => {
            if (!memoPluginContext.ParamRewrites) {
                memoPluginContext.ParamRewrites = new Map()
            }
            memoPluginContext.ParamRewrites.set(
                it.originalPeer,
                () => factory.createMemoParameterAccess(it.name),
            )
        })
    })
}

export function checkedPostAnalysis() {
    return (program: arkts.Program, options: arkts.CompilationOptions, context: arkts.PluginContext) => {
        if (canSkipProgram(context, program)) {
            return
        }

        const globalMemoPluginContext = globalMemoPluginContextFromContext(context)
        const memoPluginContext = globalMemoPluginContext.getOrCreatePerProgramContext(program.peer)
        const pluginOptions = memoPluginOptionsFromContext(context)

        markUpCallExpressions(globalMemoPluginContext, memoPluginContext, pluginOptions.trackContentParam)
        markUpAssignmentExpressions(globalMemoPluginContext, memoPluginContext, pluginOptions.trackContentParam)
        markUpProperties(globalMemoPluginContext, memoPluginContext, pluginOptions.trackContentParam)
        markUpParams(memoPluginContext)
    }
}
