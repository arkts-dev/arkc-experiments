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
#include "checker/types/ets/methodType.h"
#include "compiler/lowering/ets/fieldAccessorConstruction.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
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
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {
using checker::Checker;
using checker::ObjectType;

ir::MethodDefinition *CreateFieldConstructor(checker::Checker *checker, std::vector<ir::ClassProperty *> const &fields)
{
    auto *allocator = checker->Allocator();
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    for (auto *property : fields) {
        auto name = property->Id()->Name();
        auto *parameter = checker->ProgramAllocNode<ir::Identifier>(name, allocator);
        parameter->SetTypeAnnotation(property->TypeAnnotation()->Clone(allocator, parameter));
        params.push_back(checker->ProgramAllocNode<ir::ParameterExpression>(parameter, false, allocator));
    }
    auto *body =
        checker->ProgramAllocNode<ir::BlockStatement>(allocator, ArenaVector<ir::Statement *>(allocator->Adapter()));
    auto *id = checker->ProgramAllocNode<ir::Identifier>(Signatures::CTOR, allocator);
    auto signature = ir::FunctionSignature(nullptr, std::move(params), nullptr);
    auto flags = ir::ScriptFunctionFlags::CONSTRUCTOR | ir::ScriptFunctionFlags::EXPRESSION;
    auto *func = checker->ProgramAllocNode<ir::ScriptFunction>(
        allocator,
        ir::ScriptFunction::ScriptFunctionData {body, std::move(signature), flags, ir::ModifierFlags::PUBLIC});
    func->SetIdent(id);
    return checker->ProgramAllocNode<ir::MethodDefinition>(
        ir::MethodDefinitionKind::CONSTRUCTOR, id->Clone(allocator, nullptr),
        checker->ProgramAllocNode<ir::FunctionExpression>(func), ir::ModifierFlags::NONE, allocator, false);
}

bool HasInterfaceFieldAccessors(ir::ClassDefinition const *owner, ir::ClassProperty const *field)
{
    auto generated = [&](auto &&self, ir::MethodDefinition const *method) -> bool {
        if (method->OriginalNode() == field && (method->IsGetter() || method->IsSetter())) {
            return true;
        }
        return std::any_of(method->Overloads().begin(), method->Overloads().end(),
                           [&](auto *overload) { return self(self, overload); });
    };
    return std::any_of(owner->Body().begin(), owner->Body().end(), [&](auto *node) {
        return node->IsMethodDefinition() && generated(generated, node->AsMethodDefinition());
    });
}

static ir::BlockStatement *CreateFieldAccessorBody(Checker *checker, ObjectType *storageOwner, ir::ClassProperty *field,
                                                   bool setter)
{
    auto *allocator = checker->Allocator();
    auto name = field->Id()->Name();
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    ir::Expression *receiver = checker->ProgramAllocNode<ir::ThisExpression>();
    if (storageOwner != nullptr) {
        // An annotated local would be narrowed back to this concrete class,
        // recursively selecting this accessor. An ordinary checked upcast keeps
        // the ancestor's static field view and its applied generic arguments.
        auto *view = checker->ProgramAllocNode<ir::TSAsExpression>(
            receiver, checker->ProgramAllocNode<ir::OpaqueTypeNode>(storageOwner, allocator), false);
        view->SetOriginalNode(field);
        receiver = view;
    }
    auto *member = checker->ProgramAllocNode<ir::MemberExpression>(
        receiver, checker->ProgramAllocNode<ir::Identifier>(name, allocator), ir::MemberExpressionKind::PROPERTY_ACCESS,
        false, false);
    if (setter) {
        auto *assignment = checker->ProgramAllocNode<ir::AssignmentExpression>(
            member, checker->ProgramAllocNode<ir::Identifier>(name, allocator),
            lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
        statements.push_back(checker->ProgramAllocNode<ir::ExpressionStatement>(assignment));
    } else {
        statements.push_back(checker->ProgramAllocNode<ir::ReturnStatement>(member));
    }
    return checker->ProgramAllocNode<ir::BlockStatement>(allocator, std::move(statements));
}

static ir::MethodDefinition *CreateFieldAccessorDeclaration(Checker *checker, ir::ClassProperty *field,
                                                            checker::Type *type, bool setter, bool overrides,
                                                            ir::BlockStatement *body)
{
    auto *allocator = checker->Allocator();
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
    auto flags = ir::ScriptFunctionFlags::METHOD |
                 (setter ? ir::ScriptFunctionFlags::SETTER
                         : ir::ScriptFunctionFlags::GETTER | ir::ScriptFunctionFlags::HAS_RETURN);
    ArenaVector<ir::Expression *> parameters(allocator->Adapter());
    if (setter) {
        auto *parameter = checker->ProgramAllocNode<ir::Identifier>(name, allocator);
        parameter->SetTypeAnnotation(checker->ProgramAllocNode<ir::OpaqueTypeNode>(type, allocator));
        parameters.push_back(checker->ProgramAllocNode<ir::ParameterExpression>(parameter, false, allocator));
    }
    ir::TypeNode *annotation = setter ? nullptr : checker->ProgramAllocNode<ir::OpaqueTypeNode>(type, allocator);
    if (body == nullptr) {
        flags |= ir::ScriptFunctionFlags::EXTERNAL;
    }
    auto *function = checker->ProgramAllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {
                       body, ir::FunctionSignature(nullptr, std::move(parameters), annotation), flags, modifiers});
    function->SetIdent(checker->ProgramAllocNode<ir::Identifier>(name, allocator));
    function->SetOriginalNode(field);
    auto *method = checker->ProgramAllocNode<ir::MethodDefinition>(
        setter ? ir::MethodDefinitionKind::SET : ir::MethodDefinitionKind::GET,
        checker->ProgramAllocNode<ir::Identifier>(name, allocator),
        checker->ProgramAllocNode<ir::FunctionExpression>(function), modifiers, allocator, false);
    method->SetOriginalNode(field);
    method->IterateRecursively(
        [](ir::AstNode *node) { node->Iterate([node](ir::AstNode *child) { child->SetParent(node); }); });
    SetSourceRangesRecursively(method, field->Range());
    return method;
}

ir::MethodDefinition *CreateFieldAccessor(Checker *checker, ir::ClassProperty *field, checker::Type *type, bool setter)
{
    auto *allocator = checker->Allocator();
    auto *body =
        checker->ProgramAllocNode<ir::BlockStatement>(allocator, ArenaVector<ir::Statement *>(allocator->Adapter()));
    return CreateFieldAccessorDeclaration(checker, field, type, setter, false, body);
}

static void BuildFieldAccessors(Checker *checker, ObjectType *owner, varbinder::LocalVariable *storage,
                                ObjectType *storageOwner, bool getterOverride, bool setterOverride)
{
    auto *definition = owner->GetDeclNode()->AsClassDefinition();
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
        if (group != nullptr && (setter ? group->HasSetter() : group->HasGetter())) {
            continue;
        }
        auto *body = field->HasAnyModifier(ir::ModifierFlags::DECLARE)
                         ? nullptr
                         : CreateFieldAccessorBody(checker, storageOwner, field, setter);
        bool const overrides = setter ? setterOverride : getterOverride;
        auto *method = CreateFieldAccessorDeclaration(checker, field, type, setter, overrides, body);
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

void MaterializeInheritedFieldAccessors(Checker *checker, ObjectType *owner, ObjectType *storageOwner,
                                        varbinder::LocalVariable *field, bool getter, bool setter)
{
    BuildFieldAccessors(checker, owner, field, storageOwner, getter, setter);
}

void MaterializeInterfaceFieldAccessors(Checker *checker, ObjectType *owner)
{
    for (auto *variable : owner->Fields(checker)) {
        auto *field = variable->Declaration()->Node()->AsClassProperty();
        if (!field->HasAnyModifier(ir::ModifierFlags::GETTER_SETTER) ||
            HasInterfaceFieldAccessors(owner->GetDeclNode()->AsClassDefinition(), field)) {
            continue;
        }
        if (!variable->HasFlag(varbinder::VariableFlags::PUBLIC)) {
            checker->LogError(diagnostic::INTERFACE_PROP_NOT_PUBLIC, {}, field->Start());
        }
        checker->CheckReadonlyClassPropertyInImplementedInterface(owner, variable);
        BuildFieldAccessors(checker, owner, variable, nullptr, field->HasAnyModifier(ir::ModifierFlags::GETTER),
                            field->HasAnyModifier(ir::ModifierFlags::SETTER));
    }
}
}  // namespace ark::es2panda::compiler
