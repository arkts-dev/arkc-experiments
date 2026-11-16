/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "checker/typeCreation.h"
#include "util/helpers.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classProperty.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/expressions/memberExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "lateInitialization.h"

#include "checker/checker.h"
#include "ir/ets/unionType.h"

namespace ark::es2panda::compiler {

using AstNodePtr = ir::AstNode *;

static ir::ClassProperty *TransformerClassProperty(public_lib::Context *ctx, ir::ClassProperty *property)
{
    auto checker = ctx->GetChecker();
    auto allocator = ctx->allocator;

    auto annotationType = checker::CreateUnionType(checker, {property->TsType(), checker->GlobalUndefinedType()});
    auto typeAnnotation = allocator->New<ir::OpaqueTypeNode>(annotationType, allocator);
    ES2PANDA_ASSERT(typeAnnotation);
    typeAnnotation->SetParent(property);
    typeAnnotation->SetTsType(annotationType);
    property->SetTypeAnnotation(typeAnnotation);
    property->SetTsType(annotationType);
    property->Key()->Variable()->SetTsType(annotationType);
    property->ClearModifiers(ir::ModifierFlags::DEFINITE);
    return property;
}

static ir::AstNode *TransformerMemberExpression(ir::MemberExpression *memberExpr, public_lib::Context *ctx)
{
    auto checker = ctx->GetChecker();
    auto allocator = ctx->Allocator();
    auto originalType = memberExpr->TsType();

    auto parent = memberExpr->Parent();
    if (parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == memberExpr &&
        parent->AsAssignmentExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        memberExpr->SetTsType(originalType);
        parent->AsAssignmentExpression()->SetTsType(originalType);
        return memberExpr;
    }

    // The field stores undefined until initialized. Preserve its checked read type
    // with a cast after the runtime guard, without rebinding or rechecking the source expression.
    auto *storageType = checker::CreateUnionType(checker, {originalType, checker->GlobalUndefinedType()});
    memberExpr->SetTsType(storageType);
    ArenaVector<ir::Expression *> arguments {allocator->Adapter()};
    arguments.push_back(memberExpr);
    auto *checked = util::NodeAllocator::ForceSetParent<ir::IntrinsicNode>(
        allocator, "checkdefined", std::move(arguments));
    checked->SetTsType(storageType);
    checked->SetRange(memberExpr->Range());
    auto *typeNode = allocator->New<ir::OpaqueTypeNode>(originalType, allocator);
    auto *res = util::NodeAllocator::ForceSetParent<ir::TSAsExpression>(allocator, checked, typeNode, false);
    res->SetTsType(originalType);
    res->SetRange(memberExpr->Range());
    res->SetParent(parent);

    return res;
}

bool LateInitializationConvert::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        [ctx = Context()](ir::AstNode *node) -> AstNodePtr {
            if (node->IsMemberExpression()) {
                auto property = node->AsMemberExpression()->Property();
                if (!(property->IsIdentifier() && property->AsIdentifier()->Variable() != nullptr)) {
                    return node;
                }
                auto decl = property->AsIdentifier()->Variable()->Declaration();
                if (decl != nullptr && decl->Node() != nullptr && decl->Node()->IsClassProperty() &&
                    decl->Node()->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
                    return TransformerMemberExpression(node->AsMemberExpression(), ctx);
                }
            }
            return node;
        });

    program->Ast()->TransformChildrenRecursively(
        [ctx = Context()](ir::AstNode *node) -> AstNodePtr {
            if (node->IsClassProperty() && node->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
                return TransformerClassProperty(ctx, node->AsClassProperty());
            }
            return node;
        });
    return true;
}
}  // namespace ark::es2panda::compiler
