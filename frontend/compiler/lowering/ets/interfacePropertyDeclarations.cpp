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

#include "compiler/lowering/ets/interfacePropertyDeclarations.h"

#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/unionType.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/typeNode.h"
#include "public/public.h"

#include <algorithm>

namespace ark::es2panda::compiler {

static ir::BlockStatement *DefaultBody(public_lib::Context *ctx, bool setter)
{
    auto *allocator = ctx->Allocator();
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    if (setter) {
        auto *name = ctx->AllocNode<ir::Identifier>(Signatures::INVALID_STOREACCESS_ERROR, allocator,
                                                   ir::Identifier::Lookup::PRELUDE);
        ArenaVector<ir::Expression *> arguments(allocator->Adapter());
        auto *error = ctx->AllocNode<ir::NewClassInstanceExpression>(name, std::move(arguments));
        statements.push_back(ctx->AllocNode<ir::ThrowStatement>(error));
    } else {
        statements.push_back(ctx->AllocNode<ir::ReturnStatement>(ctx->AllocNode<ir::UndefinedLiteral>()));
    }
    return ctx->AllocNode<ir::BlockStatement>(allocator, std::move(statements));
}

static ir::TypeNode *AccessorType(public_lib::Context *ctx, ir::ClassProperty *field)
{
    auto *allocator = ctx->Allocator();
    auto *annotation = field->TypeAnnotation()->Clone(allocator, nullptr);
    if (!field->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
        return annotation;
    }
    if (annotation->IsUnionType()) {
        auto const &types = annotation->AsUnionType()->Types();
        if (std::any_of(types.begin(), types.end(), [](auto *type) { return type->IsUndefinedType(); })) {
            return annotation;
        }
    }
    ArenaVector<ir::TypeNode *> types(allocator->Adapter());
    types.push_back(annotation);
    types.push_back(ctx->AllocNode<ir::UndefinedType>(allocator));
    return ctx->AllocNode<ir::UnionType>(std::move(types), allocator);
}

static ir::MethodDefinition *CreateAccessor(public_lib::Context *ctx, ir::ClassProperty *field,
                                            ir::MethodDefinitionKind kind, bool ambient)
{
    auto *allocator = ctx->Allocator();
    bool const setter = kind == ir::MethodDefinitionKind::SET;
    bool const optional = field->HasAnyModifier(ir::ModifierFlags::OPTIONAL);
    auto flags = ir::ModifierFlags::PUBLIC;
    if (!optional) {
        flags |= ir::ModifierFlags::ABSTRACT;
    } else {
        flags |= ir::ModifierFlags::OPTIONAL;
        if (ambient) {
            flags |= ir::ModifierFlags::DEFAULT;
        }
    }
    auto functionFlags = ir::ScriptFunctionFlags::INTERFACE_PROPERTY | ir::ScriptFunctionFlags::METHOD |
                         (setter ? ir::ScriptFunctionFlags::SETTER : ir::ScriptFunctionFlags::GETTER);
    auto name = field->Id()->Name();
    ArenaVector<ir::Expression *> parameters(allocator->Adapter());
    auto *result = AccessorType(ctx, field);
    if (setter) {
        auto *identifier = ctx->AllocNode<ir::Identifier>(name, allocator);
        parameters.push_back(ctx->AllocNode<ir::ParameterExpression>(
            identifier, result, ir::ParameterExpression::Kind::REQUIRED, allocator));
        result = nullptr;
    }
    auto *body = optional && !ambient ? DefaultBody(ctx, setter) : nullptr;
    auto *function = ctx->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {
                       body, ir::FunctionSignature(nullptr, std::move(parameters), result), functionFlags, flags});
    auto *method =
        ctx->AllocNode<ir::MethodDefinition>(kind, ctx->AllocNode<ir::Identifier>(name, allocator),
                                             ctx->AllocNode<ir::FunctionExpression>(function), flags, allocator, false);
    function->SetIdent(ctx->AllocNode<ir::Identifier>(name, allocator));
    method->SetOriginalNode(field);
    function->SetOriginalNode(field);

    auto range = field->Range();
    if (field->HasAnnotations()) {
        ArenaVector<ir::AnnotationUsage *> annotations(allocator->Adapter());
        annotations.reserve(field->Annotations().size());
        for (auto *annotation : field->Annotations()) {
            annotations.push_back(annotation->Clone(allocator, function)->AsAnnotationUsage());
            if (annotation->Start().index < range.start.index) {
                range.start = annotation->Start();
            }
        }
        function->SetAnnotations(std::move(annotations));
    }
    method->SetRange(range);
    function->SetRange(range);
    method->Id()->SetRange(field->Id()->Range());
    function->Id()->SetRange(field->Id()->Range());
    RefineSourceRanges(method);
    return method;
}

void LowerInterfaceProperties(public_lib::Context *ctx, ir::TSInterfaceBody *body)
{
    ES2PANDA_ASSERT(body->Parent()->IsTSInterfaceDeclaration());
    auto const &members = body->Body();
    auto first = std::find_if(members.begin(), members.end(), [](auto *node) { return node->IsClassProperty(); });
    if (first == members.end()) {
        return;
    }
    bool const ambient = body->Parent()->HasAnyModifier(ir::ModifierFlags::DECLARE);
    auto needsSetter = [](auto *node) {
        return node->IsClassProperty() && !node->HasAnyModifier(ir::ModifierFlags::READONLY);
    };
    ArenaVector<ir::AstNode *> declarations(ctx->Allocator()->Adapter());
    declarations.reserve(members.size() + std::count_if(first, members.end(), needsSetter));
    declarations.insert(declarations.end(), members.begin(), first);
    for (auto it = first; it != members.end(); ++it) {
        if (!(*it)->IsClassProperty()) {
            declarations.push_back(*it);
            continue;
        }
        // Keep the written property as the source for declaration output.
        // Each live accessor owns its own type and receives one ordinary binding.
        auto *field = (*it)->AsClassProperty();
        declarations.push_back(CreateAccessor(ctx, field, ir::MethodDefinitionKind::GET, ambient));
        if (needsSetter(field)) {
            declarations.push_back(CreateAccessor(ctx, field, ir::MethodDefinitionKind::SET, ambient));
        }
        field->SetParent(nullptr);
    }
    body->SetBody(std::move(declarations));
}

}  // namespace ark::es2panda::compiler
