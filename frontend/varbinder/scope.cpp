/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classElement.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "ir/base/classProperty.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

#include <algorithm>

namespace ark::es2panda::varbinder {
bool FunctionParamScope::HasReceiver() const
{
    return !Params().empty() && Params().front()->Name() == Binder::MANDATORY_PARAM_THIS;
}

parser::Program *Scope::DeclaringProgram() const noexcept
{
    auto *node = root_->Node();
    return node != nullptr && node->IsModule() ? node->AsModule()->Program() : nullptr;
}

const FunctionScope *Scope::EnclosingVariableScope() const noexcept
{
    for (auto *scope = this; scope != nullptr; scope = scope->Parent()) {
        if (scope->IsFunctionVariableScope()) {
            return scope->AsFunctionVariableScope();
        }
    }
    return nullptr;
}

bool Scope::IsSuperscopeOf(const varbinder::Scope *subscope) const noexcept
{
    while (subscope != nullptr) {
        if (subscope == this) {
            return true;
        }
        subscope = subscope->Parent();
    }
    return false;
}

Variable *Scope::FindLocal(const util::StringView &name, [[maybe_unused]] ResolveBindingOptions options) const
{
    if (bindings_ == nullptr) {
        return nullptr;
    }
    auto it = bindings_->find(name);
    return it == bindings_->end() ? nullptr : it->second;
}

Scope::VariableMap &Scope::WritableBindings()
{
    if (bindings_ == nullptr) {
        // Most populated scopes have one or two bindings.
        bindings_ = ArenaAllocator::New<VariableMap>(2U);
    }
    return *bindings_;
}

Scope::InsertResult Scope::InsertBinding(const util::StringView &name, Variable *const var)
{
    ES2PANDA_ASSERT(var != nullptr);
    return WritableBindings().try_emplace(name, var);
}

Scope::InsertResult Scope::InsertOrAssignBinding(const util::StringView &name, Variable *const var)
{
    ES2PANDA_ASSERT(var != nullptr);
    return WritableBindings().insert_or_assign(name, var);
}

Scope::VariableMap::size_type Scope::EraseBinding(const util::StringView &name)
{
    if (bindings_ == nullptr) {
        return 0U;
    }
    auto it = bindings_->find(name);
    if (it == bindings_->end() ||
        (it->second->IsLocalVariable() &&
         it->second->AsLocalVariable()->Declaration()->Node()->IsImportNamespaceSpecifier())) {
        return 0U;
    }
    bindings_->erase(it);
    return 1U;
}

std::vector<std::pair<util::StringView, Variable *>> Scope::CodegenOrderedBindings() const
{
    const auto &bindings = Bindings();
    std::vector<std::pair<util::StringView, Variable *>> result(bindings.begin(), bindings.end());
    std::sort(result.begin(), result.end(), [](const auto &a, const auto &b) { return a.first < b.first; });
    return result;
}

LexicalBinding Scope::FindLexical(const ir::Identifier *use) const
{
    auto name = use->Name();
    if (use->LookupOrigin() == ir::Identifier::Lookup::PRELUDE) {
        auto *scope = this;
        while (!scope->IsGlobalScope()) {
            scope = scope->Parent();
        }
        auto *prelude = scope->AsGlobalScope()->Prelude();
        return {prelude->FindLocal(name, ResolveBindingOptions::ALL), 0};
    }
    return FindLexical(name, use);
}

static Variable *FindInClass(const Scope *scope, util::StringView name, const ir::AstNode *use)
{
    auto *owner = scope->Node();
    if (owner == nullptr || !owner->IsClassDefinition()) {
        return nullptr;
    }
    // A module body introduces lexical names. An ordinary class member needs a receiver.
    if (owner->AsClassDefinition()->IsModule()) {
        return scope->FindLocal(name, ResolveBindingOptions::ALL);
    }
    if (!owner->AsClassDefinition()->IsEnumTransformed()) {
        // Recover nested declarations even when the class syntax was rejected.
        return scope->FindLocal(name, ResolveBindingOptions::ALL_DECLARATION | ResolveBindingOptions::TYPE_ALIASES);
    }

    auto *field = scope->FindLocal(name, ResolveBindingOptions::STATIC_VARIABLES);
    if (field == nullptr || !field->Declaration()->Node()->IsClassProperty() ||
        field->Declaration()->Node()->AsClassProperty()->OriginEnumMember() == nullptr) {
        return nullptr;
    }
    auto *property = util::Helpers::FindAncestorGivenByType(use, ir::AstNodeType::CLASS_PROPERTY);
    if (property == nullptr || property->Parent() != owner) {
        return nullptr;
    }
    auto *initializer = property->AsClassProperty()->EnumInitializer();
    return initializer != nullptr && ir::IsInSubtree(use, initializer) ? field : nullptr;
}

LexicalBinding Scope::FindLexical(util::StringView name, const ir::AstNode *use) const
{
    uint32_t depth = 0;
    for (auto *scope = this; scope != nullptr; scope = scope->Parent()) {
        auto kind = scope->Type();
        auto *variable = kind == ScopeType::CLASS ? FindInClass(scope, name, use)
                                                  : scope->FindLocal(name, ResolveBindingOptions::ALL);
        if (variable != nullptr) {
            return {variable, depth};
        }
        if (kind == ScopeType::FUNCTION) {
            ++depth;
            // FindLocal also searched the parameters. Do not probe them twice.
            if (scope->Parent() == scope->AsFunctionScope()->ParamScope() && scope->Parent() != nullptr) {
                scope = scope->Parent();
            }
        } else if (scope == this && kind == ScopeType::FUNCTION_PARAM) {
            // A default expression starts outside the function body.
            ++depth;
        }
    }
    return {};
}

Variable *Scope::AddLocalInterfaceVariable(ArenaAllocator *allocator, Decl *newDecl)
{
    auto [iter, inserted] =
        InsertBinding(newDecl->Name(), allocator->New<LocalVariable>(newDecl, VariableFlags::INTERFACE));
    if (!inserted) {
        return nullptr;
    }

    auto *var = iter->second;
    if (newDecl->Node() != nullptr) {
        newDecl->Node()->AsTSInterfaceDeclaration()->Id()->SetVariable(var);
    }
    return var;
}

Variable *Scope::AddLocalTypeAliasVariable(ArenaAllocator *allocator, Decl *newDecl)
{
    auto *alias = allocator->New<LocalVariable>(newDecl, VariableFlags::TYPE_ALIAS);
    auto *var = InsertBinding(newDecl->Name(), alias).first->second;
    newDecl->Node()->AsTSTypeAliasDeclaration()->Id()->SetVariable(var);
    return var;
}

Variable *Scope::AddLocalClassVariable(ArenaAllocator *allocator, Decl *newDecl)
{
    auto isNamespaceTransformed = newDecl->Node()->AsClassDefinition()->IsNamespaceTransformed();
    auto isEnumTransformed = newDecl->Node()->AsClassDefinition()->IsEnumTransformed();
    VariableFlags flag = isNamespaceTransformed ? VariableFlags::NAMESPACE
                         : isEnumTransformed    ? VariableFlags::ENUM_LITERAL
                                                : VariableFlags::CLASS;
    auto [iter, inserted] = InsertBinding(newDecl->Name(), allocator->New<LocalVariable>(newDecl, flag));
    if (!inserted) {
        return nullptr;
    }

    auto *var = iter->second;
    newDecl->Node()->AsClassDefinition()->Ident()->SetVariable(var);
    return var;
}

Variable *Scope::AddLocal(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl)
{
    switch (newDecl->Type()) {
        case DeclType::ENUM_LITERAL: {
            auto *literal = allocator->New<LocalVariable>(newDecl, VariableFlags::ENUM_LITERAL);
            auto *var = InsertBinding(newDecl->Name(), literal).first->second;
            newDecl->Node()->AsTSEnumDeclaration()->Key()->SetVariable(var);
            return var;
        }
        case DeclType::INTERFACE: {
            return AddLocalInterfaceVariable(allocator, newDecl);
        }
        case DeclType::CLASS: {
            return AddLocalClassVariable(allocator, newDecl);
        }
        case DeclType::TYPE_ALIAS: {
            return AddLocalTypeAliasVariable(allocator, newDecl);
        }
        case DeclType::TYPE_PARAMETER: {
            auto *var = allocator->New<LocalVariable>(newDecl, VariableFlags::TYPE_PARAMETER);
            return InsertBinding(newDecl->Name(), var).first->second;
        }
        default: {
            if (currentVariable != nullptr) {
                return nullptr;
            }

            return InsertBinding(newDecl->Name(), allocator->New<LocalVariable>(newDecl, VariableFlags::NONE)).first->second;
        }
    }
}

template <typename T>
Variable *FunctionScope::AddUnique(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl,
                                   VariableFlags flags)
{
    if (currentVariable != nullptr) {
        return nullptr;
    }
    return InsertBinding(newDecl->Name(), allocator->New<T>(newDecl, flags)).first->second;
}

Variable *ParamScope::AddParameter(ArenaAllocator *allocator, Decl *newDecl, VariableFlags flags)
{
    ES2PANDA_ASSERT(newDecl->IsParameterDecl());

    auto *param = allocator->New<LocalVariable>(newDecl, flags);
    ES2PANDA_ASSERT(param != nullptr);
    param->SetScope(this);

    params_.emplace_back(param);
    InsertBinding(newDecl->Name(), param);

    return param;
}

std::pair<Variable *, bool> ParamScope::TryAddParameter(Binder *binder, ir::Expression *parameter)
{
    auto name =
        parameter->IsIdentifier() ? parameter->AsIdentifier()->Name() : parameter->AsParameterExpression()->Name();
    if (name.Is(ERROR_LITERAL)) {
        name = compiler::GenName(binder->GetContext()).View();
    }
    if (auto *existing = FindLocal(name, ResolveBindingOptions::BINDINGS)) {
        return {existing, false};
    }
    auto *decl = binder->Allocator()->New<ParameterDecl>(name);
    decl->BindNode(parameter);
    return {AddParameter(binder->Allocator(), decl, VariableFlags::LOCAL), true};
}

Variable *FunctionParamScope::AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl)
{
    // The local holding a defaulted parameter belongs to the parameter scope.
    // Only the incoming ABI slot participates in Params().
    ES2PANDA_ASSERT(newDecl->IsLetDecl());
    return AddLocal(allocator, currentVariable, newDecl);
}

Variable *AnnotationParamScope::AddBinding([[maybe_unused]] ArenaAllocator *allocator,
                                           [[maybe_unused]] Variable *currentVariable, [[maybe_unused]] Decl *newDecl)
{
    auto *ident = newDecl->Node()->AsClassProperty()->Id();
    ES2PANDA_ASSERT(ident != nullptr);
    auto annoVar = allocator->New<LocalVariable>(newDecl, VariableFlags::PROPERTY);
    auto var = InsertBinding(ident->Name(), annoVar).first->second;
    if (var != nullptr) {
        var->SetScope(this);
        ident->SetVariable(var);
    }
    return var;
}

Variable *FunctionScope::AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl)
{
    ir::Identifier *ident {};
    Variable *var {};
    switch (newDecl->Type()) {
        case DeclType::ENUM_LITERAL: {
            var = AddUnique<LocalVariable>(allocator, currentVariable, newDecl, VariableFlags::ENUM_LITERAL);
            ident = newDecl->Node()->AsTSEnumDeclaration()->Key();
            break;
        }
        case DeclType::INTERFACE: {
            ident = newDecl->Node()->AsTSInterfaceDeclaration()->Id();
            var = AddUnique<LocalVariable>(allocator, currentVariable, newDecl, VariableFlags::INTERFACE);
            break;
        }
        case DeclType::CLASS: {
            auto isNamespaceTransformed = newDecl->Node()->AsClassDefinition()->IsNamespaceTransformed();
            VariableFlags flag = isNamespaceTransformed ? VariableFlags::NAMESPACE : VariableFlags::CLASS;
            ident = newDecl->Node()->AsClassDefinition()->Ident();
            var = AddUnique<LocalVariable>(allocator, currentVariable, newDecl, flag);
            break;
        }
        case DeclType::TYPE_ALIAS: {
            ident = newDecl->Node()->AsTSTypeAliasDeclaration()->Id();
            var = AddUnique<LocalVariable>(allocator, currentVariable, newDecl, VariableFlags::TYPE_ALIAS);
            break;
        }
        default: {
            return AddUnique<LocalVariable>(allocator, currentVariable, newDecl, VariableFlags::NONE);
        }
    }
    if (var != nullptr) {
        var->SetScope(this);
        if (ident != nullptr) {
            ident->SetVariable(var);
        }
    }
    return var;
}

Variable *GlobalScope::AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl)
{
    switch (newDecl->Type()) {
        case DeclType::FUNC: {
            return AddUnique<GlobalVariable>(allocator, currentVariable, newDecl, VariableFlags::NONE);
        }
        case DeclType::ENUM_LITERAL: {
            return AddUnique<LocalVariable>(allocator, currentVariable, newDecl, VariableFlags::ENUM_LITERAL);
        }
        case DeclType::INTERFACE: {
            return AddUnique<LocalVariable>(allocator, currentVariable, newDecl, VariableFlags::INTERFACE);
        }
        default: {
            return AddUnique<LocalVariable>(allocator, currentVariable, newDecl, VariableFlags::NONE);
        }
    }
}

Scope::VariableMap::size_type GlobalScope::EraseBinding(const util::StringView &name)
{
    const auto erased = Scope::EraseBinding(name);
    if (erased != 0) {
        foreignBindings_.erase(name);
    }
    return erased;
}

static bool IsImportable(const Variable *var)
{
    const auto *node = var->Declaration()->Node();
    return util::Helpers::IsGlobalVar(var) || ir::IsExported(node) || ir::IsDefaultExported(node) ||
           ir::HasExportAlias(node);
}

Scope::InsertResult GlobalScope::InsertForeignBinding(const util::StringView &name, Variable *var)
{
    if (!IsImportable(var)) {
        return {Bindings().end(), false};
    }
    auto result = InsertBinding(name, var);
    if (result.second) {
        foreignBindings_.insert_or_assign(name, nullptr);
    }
    return result;
}

Scope::InsertResult GlobalScope::InsertOrAssignForeignBinding(const util::StringView &name, Variable *var)
{
    if (!IsImportable(var)) {
        return {Bindings().end(), false};
    }
    foreignBindings_.insert_or_assign(name, nullptr);
    return InsertOrAssignBinding(name, var);
}

Variable *GlobalScope::FindLocal(const util::StringView &name, ResolveBindingOptions options) const
{
    auto *local = FindExplicit(name, options);
    return local != nullptr || prelude_ == nullptr ? local : prelude_->FindExplicit(name, options);
}

bool GlobalScope::IsForeignBinding(const util::StringView &name) const
{
    return foreignBindings_.find(name) != foreignBindings_.end();
}

// LocalScope

Variable *LocalScope::AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl)
{
    return AddLocal(allocator, currentVariable, newDecl);
}

void ClassScope::InitMemberScopes(ArenaAllocator *allocator)
{
    ES2PANDA_ASSERT(!HasMemberScopes());
    members_ = allocator->New<MemberScopes>(allocator, this);
}

Variable *ClassScope::FindLocal(const util::StringView &name, ResolveBindingOptions options) const
{
    if (!HasMemberScopes()) {
        return nullptr;
    }
    if (Node() != nullptr && Node()->IsClassDefinition() && Node()->AsClassDefinition()->IsModule()) {
        compiler::ScopesInitPhase::LoadDeclaration(const_cast<ClassScope *>(this), name);
    }
    auto find = [&](ResolveBindingOptions kind, const LocalScope *scope) {
        return (options & kind) != 0 ? scope->Scope::FindLocal(name, kind) : nullptr;
    };
    if (auto *var = find(ResolveBindingOptions::TYPE_ALIASES, TypeAliasScope())) {
        return var;
    }
    if (auto *var = find(ResolveBindingOptions::VARIABLES, InstanceFieldScope())) {
        return var;
    }
    if (auto *var = find(ResolveBindingOptions::STATIC_VARIABLES, StaticFieldScope())) {
        return var;
    }
    if (auto *var = find(ResolveBindingOptions::DECLARATION, InstanceDeclScope())) {
        return var;
    }
    if (auto *var = find(ResolveBindingOptions::STATIC_DECLARATION, StaticDeclScope())) {
        return var;
    }
    if (auto *var = find(ResolveBindingOptions::METHODS, InstanceMethodScope())) {
        return var;
    }
    return find(ResolveBindingOptions::STATIC_METHODS, StaticMethodScope());
}

void ClassScope::SetBindingProps(Decl *newDecl, BindingProps *props, bool isStatic)
{
    if (newDecl->IsImportDecl()) {
        return;
    }

    switch (newDecl->Type()) {
        case DeclType::CONST:
            [[fallthrough]];
        case DeclType::READONLY:
            [[fallthrough]];
        case DeclType::LET:
            if (newDecl->Node()->IsClassProperty()) {
                props->SetBindingProps(VariableFlags::PROPERTY, newDecl->Node()->AsClassProperty()->Id(),
                                       isStatic ? StaticFieldScope() : InstanceFieldScope());
            }
            break;

        case DeclType::INTERFACE:
            props->SetBindingProps(VariableFlags::INTERFACE, newDecl->Node()->AsTSInterfaceDeclaration()->Id(),
                                   isStatic ? StaticDeclScope() : InstanceDeclScope());
            break;

        case DeclType::CLASS: {
            VariableFlags flag = VariableFlags::CLASS;
            if (newDecl->Node()->AsClassDefinition()->IsNamespaceTransformed()) {
                flag = VariableFlags::NAMESPACE;
            }
            props->SetBindingProps(flag, newDecl->Node()->AsClassDefinition()->Ident(),
                                   isStatic ? StaticDeclScope() : InstanceDeclScope());
            break;
        }

        case DeclType::ENUM_LITERAL:
            props->SetBindingProps(VariableFlags::ENUM_LITERAL, newDecl->Node()->AsTSEnumDeclaration()->Key(),
                                   isStatic ? StaticDeclScope() : InstanceDeclScope());
            break;

        case DeclType::TYPE_ALIAS:
            props->SetBindingProps(VariableFlags::TYPE_ALIAS, newDecl->Node()->AsTSTypeAliasDeclaration()->Id(),
                                   TypeAliasScope());
            break;

        case DeclType::ANNOTATIONDECL:
            props->SetBindingProps(VariableFlags::ANNOTATIONDECL,
                                   newDecl->Node()->AsAnnotationDeclaration()->GetBaseName(),
                                   isStatic ? StaticDeclScope() : InstanceDeclScope());
            break;

        case DeclType::ANNOTATIONUSAGE:
            props->SetBindingProps(VariableFlags::ANNOTATIONUSAGE, newDecl->Node()->AsAnnotationUsage()->GetBaseName(),
                                   isStatic ? StaticDeclScope() : InstanceDeclScope());
            break;

        default:
            ES2PANDA_UNREACHABLE();
    }
}

Variable *ClassScope::AddBinding(ArenaAllocator *allocator, [[maybe_unused]] Variable *currentVariable, Decl *newDecl)
{
    bool isStatic = newDecl->Node()->HasAnyModifier(ir::ModifierFlags::STATIC);
    BindingProps props;

    if (isStatic) {
        props.SetFlagsType(VariableFlags::STATIC);
    }

    SetBindingProps(newDecl, &props, isStatic);
    if (props.GetTargetScope() == nullptr) {
        return nullptr;
    }

    // First search
    const auto *foundVar = FindLocal(newDecl->Name(), ResolveBindingOptions::ALL);
    if (foundVar != nullptr) {
        // Found potential conflict in the current scope
        if (newDecl->IsTypeAliasDecl() || (!newDecl->IsLetOrConstDecl() && !newDecl->Node()->IsStatement())) {
            return nullptr;
        }

        // Non-static variables can coexist with static variables and static methods and vice versa.
        // Run second search with filtered options.
        const auto excludeOptions =
            isStatic ? ResolveBindingOptions::VARIABLES | ResolveBindingOptions::METHODS
                     : ResolveBindingOptions::STATIC_VARIABLES | ResolveBindingOptions::STATIC_METHODS;
        const auto options = ResolveBindingOptions::ALL ^ excludeOptions;
        foundVar = FindLocal(newDecl->Name(), options);
        if (foundVar != nullptr) {
            // Conflict in bindings
            return nullptr;
        }
    }

    auto *var = props.GetTargetScope()->AddBinding(allocator, nullptr, newDecl);
    if (var == nullptr) {
        return nullptr;
    }

    if (auto node = newDecl->Node(); node->IsStatement() && (node->AsStatement()->IsMethodDefinition() ||
                                                             node->IsClassProperty() || node->IsClassStaticBlock())) {
        if ((ir::AsClassElement(node->AsStatement())->Value() != nullptr) || node->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
            props.SetFlagsType(VariableFlags::INITIALIZED);
        }

        if (node->IsClassProperty() && node->AsClassProperty()->NeedInitInStaticBlock()) {
            props.SetFlagsType(VariableFlags::INIT_IN_STATIC_BLOCK);
        }
    }

    var->SetScope(this);
    var->AddFlag(props.GetFlags());

    if (props.GetIdent() != nullptr) {
        props.GetIdent()->SetVariable(var);
    }

    return var;
}

Variable *CatchParamScope::AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl)
{
    return currentVariable != nullptr ? nullptr : AddParameter(allocator, newDecl, VariableFlags::INITIALIZED);
}

Variable *CatchScope::AddBinding(ArenaAllocator *allocator, Variable *currentVariable, Decl *newDecl)
{
    if (paramScope_->FindLocal(newDecl->Name(), ResolveBindingOptions::BINDINGS) != nullptr) {
        return nullptr;
    }

    return AddLocal(allocator, currentVariable, newDecl);
}

Scope const *EnclosingCaptureScope(Scope const *scope)
{
    for (; scope != nullptr; scope = scope->Parent()) {
        // Parameters and a function's body have the same capture boundary.
        if (scope->IsFunctionParamScope()) {
            return scope->AsFunctionParamScope()->GetFunctionScope();
        }
        if (scope->IsFunctionScope() || scope->IsClassScope() || scope->IsGlobalScope()) {
            return scope;
        }
    }
    return nullptr;
}

ArenaSet<Variable *> FindCaptured(ArenaAllocator *allocator, ir::AstNode const *root,
                                 const std::function<bool(const ir::Identifier *)> &include) noexcept
{
    auto result = ArenaSet<Variable *> {allocator->Adapter()};
    auto scopes = ArenaSet<Scope *> {allocator->Adapter()};
    auto collect = [&result, &scopes, &include](ir::AstNode const *ast) {
        if (ast->IsScopeBearer() && ast->Scope() != nullptr) {
            scopes.insert(ast->Scope());
            if (ast->Scope()->IsFunctionScope()) {
                scopes.insert(ast->Scope()->AsFunctionScope()->ParamScope());
            } else if (ast->IsForUpdateStatement() || ast->IsForInStatement() || ast->IsForOfStatement() ||
                       ast->IsCatchClause()) {
                // Include the parent scope that holds the loop or catch binding.
                scopes.insert(ast->Scope()->Parent());
            }
        }
        if (ast->IsIdentifier()) {
            auto *variable = ast->AsIdentifier()->Variable();
            if (variable == nullptr || !variable->HasFlag(VariableFlags::LOCAL) ||
                !ast->AsIdentifier()->IsValueReference()) {
                return;
            }
            auto *scope = variable->GetScope();
            if (scope != nullptr && !scope->IsClassScope() && !scope->IsGlobalScope() && scopes.count(scope) == 0 &&
                (!include || include(ast->AsIdentifier()))) {
                result.insert(variable);
            }
        }
    };
    // A deferred expression can consist of just the captured identifier.
    if (root->IsIdentifier()) {
        collect(root);
    } else {
        root->IterateRecursivelyPreorder(collect);
    }
    return result;
}

}  // namespace ark::es2panda::varbinder
