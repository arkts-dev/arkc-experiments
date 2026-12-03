/**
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

#include "checker/checker.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "iterableSpreadLowering.h"


namespace ark::es2panda::compiler {

static ir::OpaqueTypeNode *CreateOpaqueTypeNode(public_lib::Context *ctx, checker::Type *type)
{
    return ctx->AllocNode<ir::OpaqueTypeNode>(type, ctx->allocator);
}

ir::Identifier *CreateSpreadTempResizableArray(public_lib::Context *ctx, checker::Type *elementType,
                                               ArenaVector<ir::Statement *> &statements)
{
    auto *const checker = ctx->GetChecker();
    auto *const parser = ctx->parser;
    auto *const tempArrayIdent = Gensym(ctx);
    auto *const tempArrayType = checker->CreateResizableArrayType(checker->WidenStringLiterals(elementType));
    tempArrayIdent->SetTsType(tempArrayType);
    statements.emplace_back(parser->CreateFormattedStatement(
        "let @@I1: Array<@@T2> = @@E3;", tempArrayIdent, CreateOpaqueTypeNode(ctx, elementType),
        CreateUninitializedResizableArray(ctx, parser->CreateFormattedExpression("0"), tempArrayType)));
    return tempArrayIdent;
}

static ir::Statement *CreateCopyResizableArrayToFixedArrayStatement(public_lib::Context *ctx,
                                                                    ir::Identifier *sourceIdent,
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

ir::Identifier *FinalizeSpreadTempArray(public_lib::Context *ctx, checker::Type *arrayType,
                                        ir::Identifier *tempArrayIdent, ArenaVector<ir::Statement *> &statements)
{
    if (!arrayType->IsArrayType()) {
        return tempArrayIdent;
    }

    auto *const checker = ctx->GetChecker();
    auto *const allocator = ctx->allocator;
    auto *const parser = ctx->parser;

    auto *const fixedArrayLengthIdent = Gensym(ctx);
    fixedArrayLengthIdent->SetTsType(checker->GlobalIntType());
    statements.emplace_back(parser->CreateFormattedStatement("let @@I1: int = @@I2.length;", fixedArrayLengthIdent,
                                                             tempArrayIdent->CloneReference(allocator, nullptr)));

    auto *const fixedArrayIdent = Gensym(ctx);
    fixedArrayIdent->SetTsType(arrayType);
    statements.emplace_back(parser->CreateFormattedStatement(
        "let @@I1 = @@E2;", fixedArrayIdent,
        CreateUninitializedFixedArray(ctx, fixedArrayLengthIdent->CloneReference(allocator, nullptr), arrayType)));
    statements.emplace_back(CreateCopyResizableArrayToFixedArrayStatement(ctx, tempArrayIdent, fixedArrayIdent));
    return fixedArrayIdent;
}

static checker::Type *GetSpreadType(ir::SpreadElement *spreadElement)
{
    if (spreadElement->GetResolvedSpreadSourceType() != nullptr) {
        return spreadElement->GetResolvedSpreadSourceType();
    }

    return spreadElement->TsType() != nullptr ? spreadElement->TsType() : spreadElement->Argument()->TsType();
}

static void AppendTupleSpreadToArray(public_lib::Context *ctx, ir::SpreadElement *spreadElement,
                                     ir::Identifier *targetArrayIdent, checker::Type *elementType,
                                     ArenaVector<ir::Statement *> &statements)
{
    auto *const allocator = ctx->allocator;
    auto *const parser = ctx->parser;
    auto *const tupleIdent = Gensym(ctx);
    auto *const tupleType = ctx->GetChecker()->NormalizeSpreadType(GetSpreadType(spreadElement))->AsTupleType();
    tupleIdent->SetTsType(tupleType);
    statements.emplace_back(parser->CreateFormattedStatement("let @@I1 = @@E2;", tupleIdent,
                                                             spreadElement->Argument()->Clone(allocator, nullptr)));
    for (size_t index = 0; index < tupleType->GetTupleSize(); ++index) {
        statements.emplace_back(parser->CreateFormattedStatement(
            "@@I1.push(@@I2[" + std::to_string(index) + "] as @@T3);",
            targetArrayIdent->CloneReference(allocator, nullptr), tupleIdent->CloneReference(allocator, nullptr),
            CreateOpaqueTypeNode(ctx, elementType)));
    }
}

static void AppendIndexableSpreadToArray(public_lib::Context *ctx, ir::SpreadElement *spreadElement,
                                         ir::Identifier *targetArrayIdent, checker::Type *elementType,
                                         ArenaVector<ir::Statement *> &statements)
{
    auto *const allocator = ctx->allocator;
    auto *const parser = ctx->parser;
    auto *const arrayIdent = Gensym(ctx);
    auto *const arrayIndexIdent = Gensym(ctx);
    arrayIdent->SetTsType(ctx->GetChecker()->NormalizeSpreadType(GetSpreadType(spreadElement)));
    statements.emplace_back(parser->CreateFormattedStatement("let @@I1 = @@E2;", arrayIdent,
                                                             spreadElement->Argument()->Clone(allocator, nullptr)));
    statements.emplace_back(parser->CreateFormattedStatement(
        "for (let @@I1: int = 0; @@I2 < @@I3.length; @@I4 = @@I5 + 1) {"
        "@@I6.push(@@I7[@@I8] as @@T9);"
        "}",
        arrayIndexIdent, arrayIndexIdent->CloneReference(allocator, nullptr),
        arrayIdent->CloneReference(allocator, nullptr), arrayIndexIdent->CloneReference(allocator, nullptr),
        arrayIndexIdent->CloneReference(allocator, nullptr), targetArrayIdent->CloneReference(allocator, nullptr),
        arrayIdent->CloneReference(allocator, nullptr), arrayIndexIdent->CloneReference(allocator, nullptr),
        CreateOpaqueTypeNode(ctx, elementType)));
}

void AppendSpreadToArray(public_lib::Context *ctx, ir::SpreadElement *spreadElement, ir::Identifier *targetArrayIdent,
                         checker::Type *elementType, ArenaVector<ir::Statement *> &statements,
                         CheckedInitializers &initializers)
{
    auto *input = CaptureLoweredInput(ctx, spreadElement->Argument(), statements, initializers);
    auto *copy = ctx->AllocNode<ir::SpreadElement>(ir::AstNodeType::SPREAD_ELEMENT, ctx->allocator,
                                                   input->CloneReference(ctx->allocator, nullptr));
    copy->SetTsType(spreadElement->TsType());
    copy->SetResolvedSpread(spreadElement->GetResolvedSpreadKind(), spreadElement->GetResolvedSpreadSourceType(),
                            spreadElement->GetResolvedSpreadElementType());
    spreadElement = copy;
    switch (spreadElement->GetResolvedSpreadKind()) {
        case ir::SpreadElement::ResolvedSpreadKind::ITERABLE: {
            auto *item = Gensym(ctx);
            statements.emplace_back(ctx->parser->CreateFormattedStatement(
                "for (const @@I1 of @@E2) { @@I3.push(@@I4 as @@T5); }", item, spreadElement->Argument(),
                targetArrayIdent->CloneReference(ctx->allocator, nullptr), item->CloneReference(ctx->allocator, nullptr),
                CreateOpaqueTypeNode(ctx, elementType)));
            return;
        }
        case ir::SpreadElement::ResolvedSpreadKind::TUPLE: {
            AppendTupleSpreadToArray(ctx, spreadElement, targetArrayIdent, elementType, statements);
            return;
        }
        case ir::SpreadElement::ResolvedSpreadKind::INDEXABLE: {
            AppendIndexableSpreadToArray(ctx, spreadElement, targetArrayIdent, elementType, statements);
            return;
        }
        case ir::SpreadElement::ResolvedSpreadKind::INVALID: {
            ES2PANDA_UNREACHABLE();
        }
    }

    ES2PANDA_UNREACHABLE();
}

}  // namespace ark::es2panda::compiler
