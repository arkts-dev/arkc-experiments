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

#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/objectMembers.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "compiler/lowering/ets/fieldAccessorConstruction.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "public/public.h"
#include "varbinder/binder.h"
#include "varbinder/variableFlags.h"

namespace ark::es2panda::compiler {
using public_lib::Context;

static ir::BlockStatement *EmptyBody(Context *ctx)
{
    auto *allocator = ctx->Allocator();
    return ctx->AllocNode<ir::BlockStatement>(allocator, ArenaVector<ir::Statement *>(allocator->Adapter()));
}

ir::MethodDefinition *CreateFieldConstructor(Context *ctx, std::vector<ir::ClassProperty *> const &fields)
{
    auto *allocator = ctx->Allocator();
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    params.reserve(fields.size());
    for (auto *property : fields) {
        auto *parameter = ctx->AllocNode<ir::Identifier>(property->Id()->Name(), allocator);
        auto *type = property->TypeAnnotation()->Clone(allocator, nullptr);
        params.push_back(ctx->AllocNode<ir::ParameterExpression>(parameter, type,
                                                                 ir::ParameterExpression::Kind::REQUIRED, allocator));
    }
    auto signature = ir::FunctionSignature(nullptr, std::move(params), nullptr);
    auto flags = ir::ScriptFunctionFlags::CONSTRUCTOR | ir::ScriptFunctionFlags::EXPRESSION;
    auto *func = ctx->AllocNode<ir::ScriptFunction>(
        allocator,
        ir::ScriptFunction::ScriptFunctionData {EmptyBody(ctx), std::move(signature), flags, ir::ModifierFlags::PUBLIC});
    func->SetIdent(ctx->AllocNode<ir::Identifier>(Signatures::CTOR, allocator));
    return ctx->AllocNode<ir::MethodDefinition>(ir::MethodDefinitionKind::CONSTRUCTOR,
                                                ctx->AllocNode<ir::Identifier>(Signatures::CTOR, allocator),
                                                ctx->AllocNode<ir::FunctionExpression>(func), ir::ModifierFlags::NONE,
                                                allocator, false);
}

static ir::BlockStatement *CreateFieldAccessorBody(Context *ctx, checker::ObjectType *storageOwner,
                                                   ir::ClassProperty *field, bool setter)
{
    auto *allocator = ctx->Allocator();
    auto name = field->Id()->Name();
    ir::Expression *receiver = ctx->AllocNode<ir::ThisExpression>();
    if (storageOwner != nullptr) {
        // Keep the applied ancestor view. Narrowing back to the concrete class
        // here would recursively select the accessor we are building.
        auto *base = ctx->AllocNode<ir::OpaqueTypeNode>(storageOwner, allocator);
        receiver = ctx->AllocNode<ir::TSAsExpression>(receiver, base, false);
        receiver->SetOriginalNode(field);
    }
    auto *member = ctx->AllocNode<ir::MemberExpression>(receiver, ctx->AllocNode<ir::Identifier>(name, allocator),
                                                        ir::MemberExpressionKind::PROPERTY_ACCESS);
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    if (setter) {
        auto *value = ctx->AllocNode<ir::Identifier>(name, allocator);
        auto *assign = ctx->AllocNode<ir::AssignmentExpression>(member, value, lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
        statements.push_back(ctx->AllocNode<ir::ExpressionStatement>(assign));
    } else {
        statements.push_back(ctx->AllocNode<ir::ReturnStatement>(member));
    }
    return ctx->AllocNode<ir::BlockStatement>(allocator, std::move(statements));
}

static ir::MethodDefinition *CreateFieldAccessorDeclaration(Context *ctx, ir::ClassProperty *field, checker::Type *type,
                                                            bool setter, bool overrides, ir::BlockStatement *body)
{
    auto *allocator = ctx->Allocator();
    auto name = field->Id()->Name();
    auto modifiers = setter && field->HasAnyModifier(ir::ModifierFlags::READONLY) ? ir::ModifierFlags::PRIVATE
                                                                                  : ir::ModifierFlags::PUBLIC;
    modifiers |= setter ? ir::ModifierFlags::SETTER : ir::ModifierFlags::GETTER;
    if (overrides) {
        modifiers |= ir::ModifierFlags::OVERRIDE;
    }
    if (field->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        modifiers |= ir::ModifierFlags::DECLARE;
    }
    // The field already declares the property. Its runtime accessors must not redeclare it in an ABC.
    auto flags = ir::ScriptFunctionFlags::METHOD | ir::ScriptFunctionFlags::SYNTHETIC |
                 (setter ? ir::ScriptFunctionFlags::SETTER
                         : ir::ScriptFunctionFlags::GETTER | ir::ScriptFunctionFlags::HAS_RETURN);
    ArenaVector<ir::Expression *> parameters(allocator->Adapter());
    auto *annotation = ctx->AllocNode<ir::OpaqueTypeNode>(type, allocator);
    if (setter) {
        auto *parameter = ctx->AllocNode<ir::Identifier>(name, allocator);
        parameters.push_back(ctx->AllocNode<ir::ParameterExpression>(
            parameter, annotation, ir::ParameterExpression::Kind::REQUIRED, allocator));
    }
    if (body == nullptr) {
        flags |= ir::ScriptFunctionFlags::EXTERNAL;
    }
    auto signature = ir::FunctionSignature(nullptr, std::move(parameters), setter ? nullptr : annotation);
    auto *function = ctx->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {body, std::move(signature), flags, modifiers});
    function->SetIdent(ctx->AllocNode<ir::Identifier>(name, allocator));
    function->SetOriginalNode(field);
    auto kind = setter ? ir::MethodDefinitionKind::SET : ir::MethodDefinitionKind::GET;
    auto *method = ctx->AllocNode<ir::MethodDefinition>(kind, ctx->AllocNode<ir::Identifier>(name, allocator),
                                                       ctx->AllocNode<ir::FunctionExpression>(function), modifiers,
                                                       allocator, false);
    method->SetOriginalNode(field);
    SetSourceRangesRecursively(method, field->Range());
    return method;
}

ir::MethodDefinition *CreateFieldAccessor(Context *ctx, ir::ClassProperty *field, checker::Type *type, bool setter)
{
    return CreateFieldAccessorDeclaration(ctx, field, type, setter, false, EmptyBody(ctx));
}

static void BuildFieldAccessors(Context *ctx, const checker::FieldImplementation &implementation)
{
    auto *checker = ctx->GetChecker();
    auto *owner = implementation.owner;
    auto *storage = implementation.field;
    auto *definition = owner->GetDeclNode()->AsClassDefinition();
    varbinder::GlobalScopeContext global(checker->Binder(), definition->Scope()->DeclaringProgram());
    checker::FlowScope flow(checker->Analyzer());
    auto *scope = definition->Scope()->AsClassScope();
    auto lexical = varbinder::LexicalScope<varbinder::ClassScope>::Enter(checker->Binder(), scope);
    checker::ScopeContext checkingScope(checker, scope);
    auto *existing =
        scope->InstanceMethodScope()->FindLocal(storage->Name(), varbinder::ResolveBindingOptions::BINDINGS);
    auto *group = existing == nullptr || existing->TsType() == nullptr || !existing->TsType()->IsMethodType()
                      ? nullptr
                      : existing->TsType()->AsMethodType();
    auto *field = storage->Declaration()->Node()->AsClassProperty();
    auto *type = checker->GetTypeOfVariable(storage);
    std::vector<ir::MethodDefinition *> added;
    for (bool setter : {false, true}) {
        bool const overrides = setter ? implementation.setter : implementation.getter;
        if (!overrides && storage->HasFlag(varbinder::VariableFlags::PROTECTED)) {
            continue;
        }
        if (group != nullptr && (setter ? group->HasSetter() : group->HasGetter())) {
            continue;
        }
        auto *body = field->HasAnyModifier(ir::ModifierFlags::DECLARE)
                         ? nullptr
                         : CreateFieldAccessorBody(ctx, implementation.storageOwner, field, setter);
        auto *method = CreateFieldAccessorDeclaration(ctx, field, type, setter, overrides, body);
        method->SetParent(definition);
        ScopesInitPhase::RunExternalNode(method, checker->Binder());
        if (method->Parent() == definition) {
            definition->EmplaceBody(method);
        }
        added.push_back(method);
    }
    if (added.empty()) {
        return;
    }
    auto *binding =
        scope->InstanceMethodScope()->FindLocal(storage->Name(), varbinder::ResolveBindingOptions::BINDINGS);
    ES2PANDA_ASSERT(binding != nullptr);
    auto *root = binding->Declaration()->Node()->AsMethodDefinition();
    // The declaration gained operations. Rebuild its immutable group from all
    // normally bound functions, retaining the unchanged functions' signatures.
    root->SetTsType(nullptr);
    binding->SetTsType(nullptr);
    // Resolving a new group visits its overloads, including the setter.
    // An existing group was already bound, so visit only the additions.
    if (root == added.front()) {
        checker->Binder()->ResolveReferencesForScopeWithContext(root, scope);
    } else {
        for (auto *method : added) {
            checker->Binder()->ResolveReferencesForScopeWithContext(method, scope);
        }
    }
    root->SetTsType(checker::BuildMethodSignature(checker, root));
    checker::ObjectMemberQuery(checker).Insert(owner, checker::PropertyType::INSTANCE_METHOD,
                                               binding->AsLocalVariable());
    for (auto *method : added) {
        checker->Analyzer().CheckNode(method);
    }
}

static ir::ParameterExpression *LiteralParameter(Context *ctx, util::StringView name, checker::Type *type)
{
    auto *allocator = ctx->Allocator();
    auto *id = ctx->AllocNode<ir::Identifier>(name, allocator);
    auto *annotation = ctx->AllocNode<ir::OpaqueTypeNode>(type, allocator);
    return ctx->AllocNode<ir::ParameterExpression>(id, annotation, ir::ParameterExpression::Kind::REQUIRED, allocator);
}

static void AddReadonlyConstructor(Context *ctx, ir::ScriptFunction *empty)
{
    auto *checker = ctx->GetChecker();
    auto *binder = checker->Binder();
    auto *owner = empty->Signature()->Owner();
    auto *definition = owner->GetDeclNode()->AsClassDefinition();
    auto *scope = definition->Scope()->AsClassScope();
    varbinder::GlobalScopeContext global(binder, scope->DeclaringProgram());
    auto lexical = varbinder::LexicalScope<varbinder::ClassScope>::Enter(binder, scope);
    checker::ScopeContext checking(checker, scope);
    auto *allocator = ctx->Allocator();
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    for (auto *field : checker::LiteralParameters(checker, owner)) {
        params.push_back(LiteralParameter(ctx, field->Name(), checker->GetTypeOfVariable(field)));
    }
    auto flags = ir::ModifierFlags::CONSTRUCTOR | ir::ModifierFlags::PUBLIC;
    if (empty->Body() == nullptr) {
        flags |= ir::ModifierFlags::DECLARE;
    }
    auto *function = ctx->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {empty->Body() == nullptr ? nullptr : EmptyBody(ctx),
                                                           ir::FunctionSignature(nullptr, std::move(params), nullptr),
                                                           ir::ScriptFunctionFlags::CONSTRUCTOR, flags});
    auto *id = ctx->AllocNode<ir::Identifier>(empty->Id()->Name(), allocator);
    function->SetIdent(id->Clone(allocator, nullptr));
    auto *method =
        ctx->AllocNode<ir::MethodDefinition>(ir::MethodDefinitionKind::CONSTRUCTOR, id,
                                             ctx->AllocNode<ir::FunctionExpression>(function), flags, allocator, false);
    SetSourceRangesRecursively(method, empty->Range());
    method->SetParent(definition);
    ScopesInitPhase::RunExternalNode(method, binder);
    if (method->Parent() == definition) {
        definition->EmplaceBody(method);
    }
    binder->ResolveReferencesForScopeWithContext(method, scope);
    auto *binding = empty->Id()->Variable();
    auto *root = binding->Declaration()->Node()->AsMethodDefinition();
    root->SetTsType(nullptr);
    binding->SetTsType(nullptr);
    root->SetTsType(checker::BuildMethodSignature(checker, root));
    checker::ObjectMemberQuery(checker).RefreshConstructors(owner);
}

static void MaterializeLiteralConstructor(Context *ctx, ir::ScriptFunction *function)
{
    if (function->Signature()->ArgCount() == 0) {
        AddReadonlyConstructor(ctx, function);
        return;
    }
    auto *scope = function->Scope()->ParamScope();
    for (auto *slot : function->Signature()->Params()) {
        auto *param = LiteralParameter(ctx, slot->Name(), slot->TsType());
        auto *binding = checker::GetParameterBinding(slot);
        binding->Declaration()->BindNode(param);
        scope->Params().push_back(binding);
        scope->InsertBinding(slot->Name(), binding);
        param->SetVariable(binding);
        param->SetTsType(slot->TsType());
        param->Ident()->SetTsType(slot->TsType());
        SetSourceRangesRecursively(param, function->Range());
        param->SetParent(function);
        function->EmplaceParams(param);
    }
}

bool FieldAccessorPhase::Perform()
{
    auto *checker = Context()->GetChecker();
    for (auto *function : checker->TakeLiteralConstructors()) {
        MaterializeLiteralConstructor(Context(), function);
    }
    for (const auto &implementation : checker->TakeFieldImplementations()) {
        BuildFieldAccessors(Context(), implementation);
    }
    return !checker->IsAnyError();
}
}  // namespace ark::es2panda::compiler
