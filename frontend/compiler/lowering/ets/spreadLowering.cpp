/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#include "checker/checker.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/variableDeclaration.h"
#include "spreadLowering.h"

#include <algorithm>
#include <string>

namespace ark::es2panda::compiler {

using AstNodePtr = ir::AstNode *;

static ir::Identifier *CreateSpreadBuffer(public_lib::Context *ctx, checker::Type *elementType,
                                          ArenaVector<ir::Statement *> &statements)
{
    auto *buffer = Gensym(ctx);
    auto *type = ctx->GetChecker()->CreateResizableArrayType(elementType);
    auto *empty = CreateUninitializedResizableArray(ctx, ctx->parser->CreateFormattedExpression("0"), type);
    statements.push_back(ctx->parser->CreateFormattedStatement("let @@I1: @@T2 = @@E3;", buffer, type, empty));
    return buffer;
}

static ir::Statement *CreateCopyIndexedElements(public_lib::Context *ctx, ir::Identifier *sourceIdent,
                                                ir::Identifier *targetIdent)
{
    auto *const allocator = ctx->allocator;
    auto *const parser = ctx->parser;
    auto *const indexIdent = Gensym(ctx);
    return parser->CreateFormattedStatement(
        "for (let @@I1: int = 0; @@I2 < @@I3.length; @@I4 = @@I5 + 1) {"
        "@@I6[@@I7] = @@I8[@@I9];"
        "}",
        indexIdent, indexIdent->CloneReference(allocator, nullptr), sourceIdent->CloneReference(allocator, nullptr),
        indexIdent->CloneReference(allocator, nullptr), indexIdent->CloneReference(allocator, nullptr),
        targetIdent->CloneReference(allocator, nullptr), indexIdent->CloneReference(allocator, nullptr),
        sourceIdent->CloneReference(allocator, nullptr), indexIdent->CloneReference(allocator, nullptr));
}

static ir::Identifier *CopyIndexedArray(public_lib::Context *ctx, ir::Identifier *source, checker::Type *arrayType,
                                        ArenaVector<ir::Statement *> &statements)
{
    auto *allocator = ctx->allocator;
    auto *result = Gensym(ctx);
    auto *length =
        ctx->parser->CreateFormattedExpression("@@I1.length.toInt()", source->CloneReference(allocator, nullptr));
    auto *storage = arrayType->IsArrayType()
                        ? CreateUninitializedFixedArray(ctx, length, arrayType)
                        : CreateUninitializedResizableArray(ctx, length,
                                                            ctx->GetChecker()->CreateResizableArrayType(
                                                                ctx->GetChecker()->GetElementTypeOfArray(arrayType)));
    statements.push_back(ctx->parser->CreateFormattedStatement("let @@I1 = @@E2;", result, storage));
    statements.push_back(CreateCopyIndexedElements(ctx, source, result));
    return result;
}

static checker::Type *GetSpreadType(ir::SpreadElement *spreadElement)
{
    if (spreadElement->GetResolvedSpreadSourceType() != nullptr) {
        return spreadElement->GetResolvedSpreadSourceType();
    }

    return spreadElement->TsType() != nullptr ? spreadElement->TsType() : spreadElement->Argument()->TsType();
}

static ir::BlockExpression *CreateSpreadArray(public_lib::Context *ctx, const ArenaVector<ir::Expression *> &elements,
                                              checker::Type *arrayType, CheckedInitializers &initializers)
{
    auto *allocator = ctx->allocator;
    auto *parser = ctx->parser;
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    auto ref = [allocator](ir::Identifier *id) { return id->CloneReference(allocator, nullptr); };
    if (elements.size() == 1 && elements.front()->IsSpreadElement() &&
        elements.front()->AsSpreadElement()->GetResolvedSpreadKind() ==
            ir::SpreadElement::ResolvedSpreadKind::INDEXABLE) {
        auto *source =
            CaptureLoweredInput(ctx, elements.front()->AsSpreadElement()->Argument(), statements, initializers);
        auto *result = CopyIndexedArray(ctx, source, arrayType, statements);
        statements.push_back(parser->CreateFormattedStatement("@@I1;", ref(result)));
        return ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    }
    auto *target = CreateSpreadBuffer(ctx, ctx->GetChecker()->GetElementTypeOfArray(arrayType), statements);
    for (auto *element : elements) {
        if (!element->IsSpreadElement()) {
            auto *value = CaptureLoweredInput(ctx, element, statements, initializers);
            statements.push_back(parser->CreateFormattedStatement("@@I1.push(@@I2);", ref(target), ref(value)));
            continue;
        }
        auto *spread = element->AsSpreadElement();
        auto *source = CaptureLoweredInput(ctx, spread->Argument(), statements, initializers);
        switch (spread->GetResolvedSpreadKind()) {
            case ir::SpreadElement::ResolvedSpreadKind::ITERABLE: {
                auto *item = Gensym(ctx);
                statements.push_back(parser->CreateFormattedStatement("for (const @@I1 of @@I2) { @@I3.push(@@I4); }",
                                                                      item, ref(source), ref(target), ref(item)));
                break;
            }
            case ir::SpreadElement::ResolvedSpreadKind::TUPLE: {
                auto *tuple = ctx->GetChecker()->NormalizeSpreadType(GetSpreadType(spread))->AsTupleType();
                for (size_t i = 0; i < tuple->GetTupleSize(); ++i) {
                    statements.push_back(parser->CreateFormattedStatement("@@I1.push(@@I2[" + std::to_string(i) + "]);",
                                                                          ref(target), ref(source)));
                }
                break;
            }
            case ir::SpreadElement::ResolvedSpreadKind::INDEXABLE: {
                auto *index = Gensym(ctx);
                statements.push_back(parser->CreateFormattedStatement(
                    "for (let @@I1: int = 0; @@I2 < @@I3.length; @@I4 = @@I5 + 1) { @@I6.push(@@I7[@@I8]); }", index,
                    ref(index), ref(source), ref(index), ref(index), ref(target), ref(source), ref(index)));
                break;
            }
            case ir::SpreadElement::ResolvedSpreadKind::INVALID:
                ES2PANDA_UNREACHABLE();
        }
    }
    auto *result = arrayType->IsArrayType() ? CopyIndexedArray(ctx, target, arrayType, statements) : target;
    statements.push_back(parser->CreateFormattedStatement("@@I1;", ref(result)));
    return util::NodeAllocator::ForceSetParent<ir::BlockExpression>(allocator, std::move(statements));
}

ir::BlockExpression *CreateSpreadLiteral(public_lib::Context *ctx, const ArenaVector<ir::Expression *> &inputs,
                                          checker::Type *type, CheckedInitializers &initializers)
{
    if (!type->IsTupleType()) {
        return CreateSpreadArray(ctx, inputs, type, initializers);
    }
    auto *allocator = ctx->allocator;
    auto ref = [allocator](ir::Identifier *id) { return id->CloneReference(allocator, nullptr); };
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    ArenaVector<ir::Expression *> elements(allocator->Adapter());
    for (auto *element : inputs) {
        if (!element->IsSpreadElement()) {
            elements.push_back(ref(CaptureLoweredInput(ctx, element, statements, initializers)));
            continue;
        }
        auto *input = element->AsSpreadElement()->Argument();
        auto *source = CaptureLoweredInput(ctx, input, statements, initializers);
        auto *tuple = ctx->GetChecker()->NormalizeSpreadType(input->TsType())->AsTupleType();
        for (size_t i = 0; i < tuple->GetTupleSize(); ++i) {
            auto *slot = Gensym(ctx);
            statements.push_back(ctx->parser->CreateFormattedStatement(
                "let @@I1 = @@I2[" + std::to_string(i) + "];", slot, ref(source)));
            elements.push_back(ref(slot));
        }
    }
    auto *result = Gensym(ctx);
    auto *literal = ctx->AllocNode<ir::ArrayExpression>(std::move(elements), allocator);
    statements.push_back(ctx->parser->CreateFormattedStatement("let @@I1: @@T2 = @@E3;", result, type, literal));
    statements.push_back(ctx->parser->CreateFormattedStatement("@@I1;", ref(result)));
    return ctx->AllocNode<ir::BlockExpression>(std::move(statements));
}

bool SpreadConstructionPhase::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        [ctx = Context()](ir::AstNode *const node) -> AstNodePtr {
            checker::Checker *const checker = ctx->GetChecker();

            if (node->IsArrayExpression() &&
                std::any_of(node->AsArrayExpression()->Elements().begin(), node->AsArrayExpression()->Elements().end(),
                            [](const auto *param) { return param->Type() == ir::AstNodeType::SPREAD_ELEMENT; })) {
                auto scopeCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), NearestScope(node));

                auto *array = node->AsArrayExpression();
                CheckedInitializers initializers;
                auto *blockExpression = CreateSpreadLiteral(ctx, array->Elements(), array->TsType(), initializers);
                blockExpression->SetParent(node->Parent());
                blockExpression->SetRange(node->Range());

                CheckLoweredNode(checker->Binder(), checker, blockExpression, initializers);
                for (auto st : blockExpression->Statements()) {
                    SetSourceRangesRecursively(st, node->Range());
                }

                return blockExpression;
            }

            return node;
        });
    return true;
}

}  // namespace ark::es2panda::compiler
