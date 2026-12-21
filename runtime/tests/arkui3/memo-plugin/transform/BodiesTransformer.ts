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
import { PositionalIdTracker } from "./utils"
import {
    functionHasFullBodyTransformation,
    functionIsExtension,
    MemoPluginContext,
    RuntimeNames
} from "../common"
import { factory } from "../MemoFactory"
import { closestMemo } from "../analysis/utils"

export interface BodiesTransformerOptions {
    transformParameters: boolean,
    transformInternals: boolean,
    transformReturns: boolean,
    transformThis: boolean,
    initializing?: ReadonlySet<arkts.KNativePointer>,
}

export const fullBodiesTransfomerOptions = { transformParameters: true, transformInternals: true, transformReturns: true }
export const partBodiesTransfomerOptions = { transformParameters: false, transformInternals: true, transformReturns: false }
export const noneBodiesTransfomerOptions = { transformParameters: false, transformInternals: false, transformReturns: false, transformThis: false }

function mayAddLastReturn(node: arkts.BlockStatement): boolean {
    return node.statements.length == 0 || (
        !arkts.isReturnStatement(node.statements[node.statements.length - 1]) &&
        !arkts.isThrowStatement(node.statements[node.statements.length - 1])
    )
}

function getDeclResolveGensymForParametesWithDefaultValue(node: arkts.Identifier) {
    const decl = arkts.compiler.declarationFromIdentifier(node)
    const parent = decl?.parent
    if (arkts.isVariableDeclarator(parent)) {
        const id = arkts.resolveGensymVariableDeclaratorForDefaultParam(parent)
        if (id) {
            return arkts.compiler.declarationFromIdentifier(id)
        }
    }
    return decl
}

export function memoInternalCall(node: arkts.AstNode) {
    if (!arkts.isCallExpression(node) || !arkts.isIdentifier(node.callee)) {
        return undefined
    }
    const name = node.callee.name
    switch (name) {
        case RuntimeNames.__CONTEXT:
        case RuntimeNames.__ID:
        case RuntimeNames.__KEY:
            return name
        default:
            return undefined
    }
}

export class BodiesTransformer extends arkts.AbstractVisitor {
    constructor(
        private memoPluginContext: MemoPluginContext,
        private positionalIdTracker: PositionalIdTracker,
    ) {
        super()
    }

    isScriptFunctionNested(node: arkts.ScriptFunction): boolean {
        return !!closestMemo(this.memoPluginContext, node)
    }

    process(node: arkts.BlockStatement, options: BodiesTransformerOptions): arkts.BlockStatement {
        this.memoPluginContext.ScriptFunctionDescriptors?.forEach(
            (_, peer: arkts.KNativePointer) => {
                const scriptFunction = new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION)
                if (this.isScriptFunctionNested(scriptFunction)) {
                    return
                }
                if (scriptFunction.modifierFlags & arkts.Es2pandaModifierFlags.MODIFIER_FLAGS_DECLARE) {
                    return
                }
                this.visitor(scriptFunction, options)
            }
        )
        return node
    }

    visitor(node: arkts.ETSModule, options: BodiesTransformerOptions): arkts.ETSModule
    visitor(node: arkts.Expression, options: BodiesTransformerOptions): arkts.Expression
    visitor(node: arkts.AstNode, options: BodiesTransformerOptions): arkts.AstNode
    visitor(node: arkts.AstNode, options: BodiesTransformerOptions): arkts.AstNode {
        if (arkts.isScriptFunction(node)) {
            const body = node.body
            if (!arkts.isBlockStatement(body)) {
                return node
            }
            const descriptor = this.memoPluginContext.ScriptFunctionDescriptors?.get(node.peer)
            const kind = descriptor?.kind
            let newOptions = options
            if (kind) {
                if (functionHasFullBodyTransformation(kind)) {
                    newOptions = { ...fullBodiesTransfomerOptions, transformThis: functionIsExtension(kind) || descriptor?.paramsInfo.implicitThis || options.transformThis }
                } else {
                    newOptions = { ...partBodiesTransfomerOptions, transformThis: functionIsExtension(kind) || descriptor?.paramsInfo.implicitThis || options.transformThis }
                }
            } else {
                newOptions = { transformParameters: true, transformInternals: true, transformReturns: false, transformThis: options.transformThis }
            }
            if (body) {
                if (functionHasFullBodyTransformation(kind) && mayAddLastReturn(body)) {
                    const fallthrough = arkts.factory.createReturnStatement(undefined)
                    fallthrough.originalPeer = body.peer
                    body.addStatement(fallthrough)
                }
                node.setBody(this.visitor(body, { ...newOptions, initializing: options.initializing }))
            }
            return node
        }

        // The default runs before this function opens its memo scope. Reads
        // of earlier parameters use their initialized locals. A surrounding
        // function's memo parameters remain visible through their state.
        if (arkts.isVariableDeclarator(node) && arkts.resolveGensymVariableDeclaratorForDefaultParam(node)) {
            let owner = node.parent
            while (owner && !arkts.isScriptFunction(owner)) owner = owner.parent
            const initializing = new Set(options.initializing)
            for (const param of owner?.getParamsCasted() ?? []) initializing.add(param.originalPeer)
            const init = node.init! as arkts.ConditionalExpression
            init.setAlternate(this.visitor(init.alternate!, { ...options, initializing }))
            return node
        }

        if (options.transformInternals) {
            switch (memoInternalCall(node)) {
                case RuntimeNames.__CONTEXT:
                    return arkts.factory.createIdentifier(RuntimeNames.CONTEXT)
                case RuntimeNames.__ID:
                    return arkts.factory.createIdentifier(RuntimeNames.ID)
                case RuntimeNames.__KEY:
                    return this.positionalIdTracker.id(RuntimeNames.__KEY)
            }
        }

        if (options.transformParameters) {
            if (arkts.isIdentifier(node)) {
                const decl = getDeclResolveGensymForParametesWithDefaultValue(node)
                if (decl && decl.peer != node.originalPeer && !options.initializing?.has(decl.originalPeer) &&
                    this.memoPluginContext.ParamRewrites?.has(decl.originalPeer)) {
                    const replacement = this.memoPluginContext.ParamRewrites?.get(decl.originalPeer)!()
                    replacement.originalPeer = node.peer
                    return replacement
                }
            }
            if (arkts.isThisExpression(node) && options.transformThis) {
                if (!arkts.isReturnStatement(node.parent)) {
                    return factory.createMemoParameterAccess(RuntimeNames.THIS)
                }
            }
        }
        if (options.transformReturns && arkts.isReturnStatement(node)) {
            let argument = node.argument
            if (arkts.isThisExpression(argument)) {
                return arkts.factory.createBlockStatement([
                    arkts.factory.createExpressionStatement(
                        factory.createRecacheCall()
                    ),
                    node,
                ])
            }
            if (argument) argument = this.visitor(argument, options)
            node.setArgument(factory.createRecacheCall(argument))
            return node
        }
        return this.visitEachChild(node, options)
    }
}
