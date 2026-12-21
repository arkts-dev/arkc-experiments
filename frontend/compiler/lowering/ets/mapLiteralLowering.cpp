/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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
#include "checker/types/ets/objectType.h"
#include "checker/types/globalTypesHolder.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/property.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/opaqueTypeNode.h"  // IWYU pragma: keep; required by CreateOpaqueTypeNode instantiation.
#include "ir/statement.h"
#include "mapLiteralLowering.h"

namespace ark::es2panda::compiler {

static ir::Expression *LowerMapLiteral(ir::ObjectExpression *expr, public_lib::Context *ctx)
{
    auto *parser = ctx->parser;
    auto *ident = Gensym(ctx);
    ArenaVector<ir::Statement *> statements(ctx->allocator->Adapter());
    statements.push_back(parser->CreateFormattedStatement("let @@I1 = new @@T2();", ident, expr->TsType()));
    for (auto *property : expr->Properties()) {
        auto *target = ident->Clone(ctx->Allocator(), nullptr);
        if (property->IsSpreadElement()) {
            statements.push_back(
                parser->CreateFormattedStatement("(@@E1).forEach((value, key) => { @@I2.set(key, value); });",
                                                 property->AsSpreadElement()->Argument(), target));
        } else {
            auto *entry = property->AsProperty();
            statements.push_back(
                parser->CreateFormattedStatement("@@I1.set(@@E2, @@E3);", target, entry->Key(), entry->Value()));
        }
    }
    statements.push_back(parser->CreateFormattedStatement("@@I1", ident->Clone(ctx->Allocator(), nullptr)));
    auto *block = ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    block->SetParent(expr->Parent());
    auto *checker = ctx->GetChecker();
    // The keys and values already have bindings in their source modules.
    // Resolve only the new references introduced by the construction.
    auto *binder = checker->Binder();
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, NearestScope(expr));
    ScopesInitPhase::RunExternalNode(block, binder);
    binder->ResolveReferencesForScope(block, NearestScope(block));
    checker::FlowScope flow(checker->Analyzer());
    checker->Analyzer().CheckNode(block);
    return block;
}

bool MapLiteralLowering::PerformForProgram(parser::Program *program)
{
    auto *checker = Context()->GetChecker();
    auto *map = checker->GetGlobalTypesHolder()->GlobalMapBuiltinType();
    program->Ast()->TransformChildrenRecursively([this, checker, map](ir::AstNode *node) -> ir::AstNode * {
        if (!node->IsObjectExpression()) {
            return node;
        }
        auto *expr = node->AsObjectExpression();
        auto *type = expr->TsType();
        // LEGACY: a spread still requires a checked callback. An override
        // of forEach can retain it and mutate the destination after the
        // literal returns. A loop over entries would lose that behavior.
        if (expr->ConstructorSignature() != nullptr || type == nullptr || !type->IsObjectType() ||
            !checker->IsTypeIdenticalTo(type->AsObjectType()->GetOriginalBaseType(), map)) {
            return node;
        }
        return LowerMapLiteral(expr, Context());
    });
    return true;
}

}  // namespace ark::es2panda::compiler
