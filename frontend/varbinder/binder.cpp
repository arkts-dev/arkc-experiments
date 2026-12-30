/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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
#include "checker/typeErasure.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "es2panda.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/module/importDeclaration.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/statement.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "util/projectSources.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <map>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::varbinder {

GlobalScopeContext::GlobalScopeContext(Binder *binder, parser::Program *program)
    : binder_(binder),
      program_(binder->Program()),
      top_(binder->TopScope()),
      scope_(binder->GetScope()),
      varScope_(binder->VarScope())
{
    binder_->SetProgram(program);
    binder_->topScope_ = program->GlobalScope();
    binder_->scope_ = binder_->topScope_;
    binder_->varScope_ = binder_->topScope_;
}

GlobalScopeContext::~GlobalScopeContext()
{
    binder_->SetProgram(program_);
    binder_->topScope_ = top_;
    binder_->scope_ = scope_;
    binder_->varScope_ = varScope_;
}

void Binder::IdentifierAnalysis()
{
    ES2PANDA_ASSERT(Program()->Ast());
    ES2PANDA_ASSERT(GetScope() == TopScope());
    ES2PANDA_ASSERT(VarScope() == TopScope());

    BuildProgram();
    ES2PANDA_ASSERT(Program()->Is<util::ModuleKind::SIMULT_MAIN>() ||
                    Program()->Records().ClassDefinitions().count(Program()->GlobalClass()) != 0);
}

void Binder::LookupTypeArgumentReferences(ir::TypeReference *typeRef)
{
    if (typeRef->HasAnnotations()) {
        for (auto *anno : typeRef->Annotations()) {
            ResolveReference(anno);
        }
    }

    if (auto *arguments = typeRef->TypeArguments(); arguments != nullptr) {
        ResolveReferences(arguments);
    }
}

bool Binder::IsSpecialName(const util::StringView &name)
{
    constexpr std::array SPECIAL_KEYWORDS = {compiler::Signatures::ANY_TYPE_NAME,
                                             compiler::Signatures::UNDEFINED, compiler::Signatures::NULL_LITERAL};

    constexpr std::array UTILITY_TYPES = {
        compiler::Signatures::FIXED_ARRAY_TYPE_NAME,
        compiler::Signatures::VALUE_ARRAY_TYPE_NAME, compiler::Signatures::AWAITED_TYPE_NAME,
        compiler::Signatures::RETURN_TYPE_TYPE_NAME};

    return std::find(SPECIAL_KEYWORDS.begin(), SPECIAL_KEYWORDS.end(), name.Utf8()) != SPECIAL_KEYWORDS.end() ||
           std::find(UTILITY_TYPES.begin(), UTILITY_TYPES.end(), name.Utf8()) != UTILITY_TYPES.end();
}

//  Auxiliary method extracted from LookupTypeReference(...) to avoid too large size
static void CreateDummyVariable(Binder *varBinder, ir::Identifier *ident)
{
    auto expressionCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, varBinder->VarScope());
    auto [decl, var] =
        varBinder->NewVarDecl<varbinder::LetDecl>(ident->Start(), compiler::GenName(varBinder->GetContext()).View());
    var->SetScope(varBinder->GetScope());
    ident->SetVariable(var);
    ident->SetTsType(var->SetTsType(varBinder->GetContext()->GetChecker()->GlobalTypeError()));
    decl->BindNode(ident);
}

static bool IsInStaticMember(ir::AstNode *node)
{
    if (node == nullptr || node->IsClassDefinition()) {
        return false;
    }
    if (node->Parent() != nullptr && node->Parent()->IsClassDefinition()) {
        return ((node->Modifiers() & ir::ModifierFlags::STATIC) != 0);
    }
    return IsInStaticMember(node->Parent());
}

static void CheckAndSetVariableReference(Binder *varBinder, ir::Identifier *ident,
                                         ark::es2panda::varbinder::Variable *resVar)
{
    if (IsInStaticMember(ident) && !IsInStaticMember(resVar->Declaration()->Node())) {
        varBinder->ThrowError(ident->Start(), diagnostic::ENCLOSING_TYPE_PARAMETER_IN_STATIC_MEMBER, {ident->Name()});
        CreateDummyVariable(varBinder, ident);
        return;
    }
    ident->SetVariable(resVar);
}

void Binder::LookupTypeReference(ir::Identifier *ident)
{
    ES2PANDA_ASSERT(ident != nullptr);
    if (ident->Variable() != nullptr && ident->Variable()->Declaration()->Node() == ident) {
        return;
    }

    auto const &name = ident->Name();
    if (IsSpecialName(name)) {
        return;
    }

    if (ident->IsErrorPlaceHolder()) {
        CreateDummyVariable(this, ident);
        return;
    }

    constexpr auto OPTIONS = ResolveBindingOptions::ALL_DECLARATION | ResolveBindingOptions::TYPE_ALIASES;
    for (auto *scope = GetScope(); scope != nullptr; scope = scope->Parent()) {
        auto *variable = scope->FindLocal(name, OPTIONS);
        if (variable == nullptr) {
            continue;
        }
        if (variable->Declaration()->IsModuleNamespaceDecl()) {
            ident->SetVariable(variable);
            return;
        }
        switch (variable->Declaration()->Node()->Type()) {
            case ir::AstNodeType::IMPORT_SPECIFIER:
            case ir::AstNodeType::IMPORT_DEFAULT_SPECIFIER:
                ES2PANDA_ASSERT(variable->TsType()->IsTypeError());
                ident->SetVariable(variable);
                ident->SetTsType(variable->TsType());
                return;
            case ir::AstNodeType::CLASS_DECLARATION:
            case ir::AstNodeType::CLASS_DEFINITION:
            case ir::AstNodeType::STRUCT_DECLARATION:
            case ir::AstNodeType::TS_ENUM_DECLARATION:
            case ir::AstNodeType::TS_INTERFACE_DECLARATION:
            case ir::AstNodeType::TS_TYPE_ALIAS_DECLARATION:
            case ir::AstNodeType::ANNOTATION_DECLARATION: {
                ident->SetVariable(variable);
                return;
            }
            case ir::AstNodeType::TS_TYPE_PARAMETER: {
                CheckAndSetVariableReference(this, ident, variable);
                return;
            }
            default: {
                break;
            }
        }
    }

    ThrowUnresolvableType(ident->Start(), name);
    CreateDummyVariable(this, ident);
}

void Binder::ResolveReferencesForScope(ir::AstNode const *const parent, Scope *const scope)
{
    parent->Iterate([this, scope](auto *node) { ResolveReferenceForScope(node, scope); });
}

void Binder::ResolveReferenceForScope(ir::AstNode *const node, Scope *const scope)
{
    switch (node->Type()) {
        case ir::AstNodeType::IDENTIFIER: {
            auto *ident = node->AsIdentifier();
            if (ident->Variable() != nullptr || ident->IsLabel()) {
                break;
            }
            if (auto const res = scope->Find(ident->Name(), ResolveBindingOptions::ALL); res.variable != nullptr) {
                ident->SetVariable(res.variable);
            }
            break;
        }
        case ir::AstNodeType::VARIABLE_DECLARATOR: {
            auto scopeCtx = LexicalScope<Scope>::Enter(this, scope);
            BuildVarDeclarator(node->AsVariableDeclarator());
            break;
        }
        /* Maybe will be used
        case ir::AstNodeType::BLOCK_STATEMENT: {
            auto scope_ctx = LexicalScope<Scope>::Enter(this, node->AsBlockStatement()->Scope());
            ResolveReferences(node);
            break;
        }
        */
        case ir::AstNodeType::BLOCK_EXPRESSION: {
            auto scopeCtx = LexicalScope<Scope>::Enter(this, node->AsBlockExpression()->Scope());
            ResolveReferences(node);
            break;
        }
        case ir::AstNodeType::SCRIPT_FUNCTION: {
            ResolveReferencesForScope(node, node->AsScriptFunction()->Scope());
            break;
        }
        default: {
            ResolveReferencesForScope(node, scope);
            break;
        }
    }
}

void Binder::ResolveReferencesForScopeWithContext(ir::AstNode *node, Scope *scope)
{
    auto lexScope = LexicalScope<Scope>::Enter(this, scope);
    ResolveReference(node);
}

static void RecordCapturedWrite(Scope const *scope, ir::Identifier const *identifier)
{
    auto *variable = identifier->Variable();
    if (variable == nullptr || ir::BindingWrite(identifier) == nullptr || !variable->HasFlag(VariableFlags::LOCAL) ||
        variable->IsGlobalVariable() || variable->HasFlag(VariableFlags::PROPERTY)) {
        return;
    }
    ES2PANDA_ASSERT(variable->GetScope() != nullptr);
    // Binding owns this annotation, including every fresh binding generation
    // created by a lowering. A one-time program pass misses writes after source
    // bodies are rebound and lets checking retain obsolete initializer facts.
    // Class initializers form a capture boundary too, even inside a function.
    if (EnclosingCaptureScope(scope) != EnclosingCaptureScope(variable->GetScope())) {
        variable->AddFlag(VariableFlags::CAPTURED_MODIFIED);
    }
}

static bool IsOwnEnumMemberReference(const ir::Identifier *identifier, const Variable *variable)
{
    const auto *declaration = variable->Declaration()->Node();
    if (!declaration->IsClassProperty() || declaration->AsClassProperty()->OriginEnumMember() == nullptr) {
        return false;
    }

    // Enum initializer expressions can name another member of the same enum.
    const auto *initializer = util::Helpers::FindAncestorGivenByType(identifier, ir::AstNodeType::CLASS_PROPERTY);
    return initializer != nullptr && initializer->Parent() == declaration->Parent() &&
           initializer->AsClassProperty()->OriginEnumMember() != nullptr;
}

void Binder::LookupIdentReference(ir::Identifier *ident)
{
    if (ident->IsErrorPlaceHolder() || ident->IsLabel()) {
        return;
    }

    const auto &name = ident->Name();
    auto res = GetScope()->Find(name, ResolveBindingOptions::ALL);
    if (res.level != 0) {
        ES2PANDA_ASSERT(res.variable != nullptr);

        ES2PANDA_ASSERT(GetScope()->EnclosingVariableScope() != nullptr);
        auto *outerFunction = GetScope()->EnclosingVariableScope()->Node();

        if ((!outerFunction->IsScriptFunction() || !outerFunction->AsScriptFunction()->IsArrow()) &&
            !res.variable->IsGlobalVariable() && res.variable->HasFlag(VariableFlags::LOCAL) && res.level > 1) {
            ThrowInvalidCapture(ident->Start(), name);
        }
    }

    if (res.variable == nullptr) {
        return;
    }

    // Module traversal order says nothing about when an imported value is initialized.
    if (ident->IsReference() && res.variable->Declaration()->IsLetOrConstDecl() &&
        !res.variable->HasFlag(VariableFlags::INITIALIZED) &&
        !res.variable->HasFlag(VariableFlags::INIT_IN_STATIC_BLOCK) &&
        res.variable->GetScope()->DeclaringProgram() == Program()) {
        ThrowTDZ(ident->Start(), name);
    }

    if (ident->IsReference() && ident->Variable() == nullptr) {
        const auto options = ResolveBindingOptions::ALL_VARIABLES | ResolveBindingOptions::ALL_METHOD |
                             ResolveBindingOptions::ALL_DECLARATION;
        auto *local = GetScope()->FindInFunctionScope(name, options).variable;
        if (local != nullptr && local->HasFlag(VariableFlags::LOCAL)) {
            ident->SetVariable(local);
        } else if (IsOwnEnumMemberReference(ident, res.variable)) {
            ident->SetVariable(res.variable);
        }
    }
    RecordCapturedWrite(GetScope(), ident);
}

void Binder::BuildClassProperty(const ir::ClassProperty *prop)
{
    ResolveReferences(prop);
}

void Binder::BuildTypeReference(ir::TypeReference *typeRef)
{
    auto *baseName = typeRef->BaseName();
    ES2PANDA_ASSERT(baseName->IsReference());

    LookupTypeReference(baseName);
    LookupTypeArgumentReferences(typeRef);
}

void Binder::BuildObjectExpression(ir::ObjectExpression *obj)
{
    // NOTE: when we try to resolve references for Object Expression
    // we visit properties, example:
    // class C { x : boolean }
    // let x: C = { x: true }
    //
    // However we visit Object Expression with _outer_ scope, not class scope.
    // That means that varbinder will try to resolve `x` as `x` from outer scope, _not from the class scope_.
    // The following code will skip resolving LHS of the property.
    // We can do it because currently LHS is still checked in the `SemanticAnalyzer::CheckObjectExprProps` function.
    for (auto expr : obj->Properties()) {
        if (expr->IsProperty()) {
            auto *prop = expr->AsProperty();
            ResolveReference(prop->Value());
        }
    }

    if (obj->TypeAnnotation() != nullptr) {
        ResolveReference(obj->TypeAnnotation());
    }
}

void Binder::InitializeInterfaceIdent(ir::TSInterfaceDeclaration *decl)
{
    auto res = GetScope()->Find(decl->Id()->Name());

    ES2PANDA_ASSERT(res.variable && res.variable->Declaration()->IsInterfaceDecl());
    res.variable->AddFlag(VariableFlags::INITIALIZED);
    decl->Id()->SetVariable(res.variable);
}

void Binder::ResolveEnumDeclaration(ir::TSEnumDeclaration *enumDecl)
{
    auto enumScopeCtx = LexicalScope<LocalScope>::Enter(this, enumDecl->Scope());

    for (auto *member : enumDecl->Members()) {
        ResolveReference(member);
    }
}

void Binder::ResolveInterfaceDeclaration(ir::TSInterfaceDeclaration *decl)
{
    RegisterRecord(decl);

    for (auto *extend : decl->Extends()) {
        ResolveReference(extend);
    }

    if (decl->HasAnnotations()) {
        for (auto *anno : decl->Annotations()) {
            ResolveReference(anno);
        }
    }

    auto scopeCtx = LexicalScope<ClassScope>::Enter(this, decl->Scope()->AsClassScope());

    for (auto *stmt : decl->Body()->Body()) {
        if (!stmt->IsClassProperty()) {
            continue;
        }

        ResolveReference(stmt);

        ES2PANDA_ASSERT(stmt->AsClassProperty()->Id() != nullptr);
        auto fieldVar =
            ResolvePropertyReference(stmt->AsClassProperty(), decl->Scope()->AsClassScope())
                ->FindLocal(stmt->AsClassProperty()->Id()->Name(), varbinder::ResolveBindingOptions::BINDINGS);
        ES2PANDA_ASSERT(fieldVar != nullptr);
        fieldVar->AddFlag(VariableFlags::INITIALIZED);
    }

    for (auto *stmt : decl->Body()->Body()) {
        if (stmt->IsClassProperty()) {
            continue;
        }
        ResolveReference(stmt);
    }
}

void Binder::BuildInterfaceDeclaration(ir::TSInterfaceDeclaration *decl)
{
    if (decl->TypeParams() != nullptr) {
        auto typeParamScopeCtx = LexicalScope<LocalScope>::Enter(this, decl->TypeParams()->Scope());
        ResolveReferences(decl->TypeParams());
        ResolveInterfaceDeclaration(decl);
        return;
    }

    ResolveInterfaceDeclaration(decl);
}

bool Binder::CanDeferMembers(const Scope *scope) const
{
    // Only the selected ABC supplies producer-checked declarations. Handwritten
    // declaration files and all sources owned by this invocation require binding.
    auto const *program = scope->DeclaringProgram();
    return program != nullptr && program->Is<util::ModuleKind::CACHE_DECL>() &&
           program->GetImportInfo().ReferencesABC() && !GetContext()->IsCompilationInput(program);
}

void Binder::BindMethod(ir::MethodDefinition *method)
{
    if (method->Function()->Scope() != nullptr) {
        return;
    }
    auto *owner = method->Id()->Variable()->GetScope()->AsClassScope();
    ES2PANDA_ASSERT(CanDeferMembers(owner) && !method->Function()->HasBody());
    auto *program = owner->DeclaringProgram();
    GlobalScopeContext global(this, program);
    auto lexical = LexicalScope<ClassScope>::Enter(this, owner);
    compiler::ScopesInitPhase::RunExternalNode(method->Function(), program);
    for (auto *overload : method->Overloads()) {
        compiler::ScopesInitPhase::RunExternalNode(overload->Function(), program);
    }
    BuildMethodDefinition(method);
}

void Binder::BuildMethodDefinition(ir::MethodDefinition *methodDef)
{
    if (methodDef->BaseOverloadMethod() != nullptr &&
        ir::TopStatement(methodDef)->AsModule()->Program() != Program() &&
        ir::TopStatement(methodDef->BaseOverloadMethod()) != ir::TopStatement(methodDef)) {
        return;
    }
    ES2PANDA_ASSERT(methodDef->Function() != nullptr);
    if (!methodDef->Function()->HasBody() && CanDeferMembers(GetScope()) && methodDef->Function()->Scope() == nullptr) {
        return;
    }
    ES2PANDA_ASSERT(methodDef->Function()->Scope() != nullptr);
    if (methodDef->Function()->TypeParams() != nullptr) {
        auto scopeCtx = LexicalScope<LocalScope>::Enter(this, methodDef->Function()->TypeParams()->Scope());
        ResolveReferences(methodDef->Function()->TypeParams());
    }
    ResolveMethodDefinition(methodDef);
}

void Binder::BuildAnnotationDeclaration(ir::AnnotationDeclaration *annoDecl)
{
    RegisterRecord(annoDecl);
    if (annoDecl->Expr()->IsIdentifier()) {
        LookupTypeReference(annoDecl->AsAnnotationDeclaration()->Expr()->AsIdentifier());
    } else {
        ResolveReference(annoDecl->Expr());
    }
    auto scopeCtx = LexicalScope<LocalScope>::Enter(this, annoDecl->Scope());
    for (auto *property : annoDecl->Properties()) {
        ResolveReference(property);
    }
    if (annoDecl->HasAnnotations()) {
        for (auto *anno : annoDecl->Annotations()) {
            ResolveReference(anno);
        }
    }
}

void Binder::BuildAnnotationUsage(ir::AnnotationUsage *annoUsage)
{
    if (annoUsage->Expr()->IsIdentifier()) {
        LookupTypeReference(annoUsage->AsAnnotationUsage()->Expr()->AsIdentifier());
    } else {
        ResolveReference(annoUsage->Expr());
    }

    for (auto *property : annoUsage->Properties()) {
        ResolveReference(property);
    }
}

void Binder::ResolveMethodDefinition(ir::MethodDefinition *methodDef)
{
    methodDef->ResolveReferences([this](auto *childNode) { ResolveReference(childNode); });

    auto *func = methodDef->Function();
    ES2PANDA_ASSERT(func != nullptr);
    if (func->HasAnnotations()) {
        for (auto *anno : func->Annotations()) {
            ResolveReference(anno);
        }
    }
    if (methodDef->HasAnyModifier(ir::ModifierFlags::STATIC) || func->IsStaticBlock()) {
        return;
    }

    auto paramScopeCtx = LexicalScope<FunctionParamScope>::Enter(this, func->Scope()->ParamScope());

    const auto &params = func->Scope()->ParamScope()->Params();
    if (!params.empty() && params.front()->Name() == MANDATORY_PARAM_THIS && !func->HasReceiver()) {
        return;  // Implicit this parameter is already inserted by ResolveReferences(), don't insert it twice.
    }

    auto *thisParam = AddMandatoryParam(MANDATORY_PARAM_THIS);
    ES2PANDA_ASSERT(thisParam != nullptr);
    thisParam->Declaration()->BindNode(thisParam_);
}

void Binder::BuildMemberExpression(ir::MemberExpression *memberExpr)
{
    ResolveReference(memberExpr->Object());

    if (memberExpr->Kind() == ir::MemberExpressionKind::ELEMENT_ACCESS) {
        ResolveReference(memberExpr->Property());
    }
}

void Binder::BuildClassDefinition(ir::ClassDefinition *classDef)
{
    RegisterRecord(classDef);

    if (classDef->TypeParams() != nullptr) {
        auto scopeCtx = LexicalScope<LocalScope>::Enter(this, classDef->TypeParams()->Scope());
        ResolveReferences(classDef->TypeParams());
        BuildClassDefinitionImpl(classDef);
        return;
    }

    BuildClassDefinitionImpl(classDef);
}

LocalScope *Binder::ResolvePropertyReference(ir::ClassProperty *prop, ClassScope *scope)
{
    ResolveReferences(prop);

    if (prop->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        return scope->StaticFieldScope();
    }

    return scope->InstanceFieldScope();
}

void Binder::BuildClassDefinitionImpl(ir::ClassDefinition *classDef)
{
    auto classCtx = LexicalScope<ClassScope>::Enter(this, classDef->Scope()->AsClassScope());

    if (classDef->IsEnumTransformed()) {
        // A conflicting user declaration must never become the generated superclass.
        auto *base = classDef->Super()->AsTypeReference()->TargetName();
        auto *scope = Program()->GlobalScope();
        auto *builtin = scope->Prelude()->FindLocal(base->Name(), ResolveBindingOptions::ALL);
        if (builtin != nullptr) {
            base->SetVariable(builtin);
        } else {
            // std.core itself declares Enum.
            ResolveReferenceForScope(base, scope);
        }
    } else if (classDef->Super() != nullptr) {
        ResolveReference(classDef->Super());
    }

    for (auto *impl : classDef->Implements()) {
        ResolveReference(impl);
    }

    if (classDef->HasAnnotations()) {
        for (auto *anno : classDef->Annotations()) {
            ResolveReference(anno);
        }
    }

    for (auto *stmt : classDef->Body()) {
        if (!stmt->IsClassProperty()) {
            continue;
        }
        auto *const prop = stmt->AsClassProperty();

        auto fieldScope = ResolvePropertyReference(prop, classDef->Scope()->AsClassScope());
        ES2PANDA_ASSERT(prop->Id() != nullptr);
        auto fieldName = prop->Id()->Name();
        if (auto fieldVar = fieldScope->FindLocal(fieldName, varbinder::ResolveBindingOptions::BINDINGS);
            fieldVar != nullptr) {
            if (fieldVar->Declaration()->Node()->IsClassProperty() &&
                fieldVar->Declaration()->Node()->AsClassProperty()->NeedInitInStaticBlock()) {
                fieldVar->AddFlag(VariableFlags::INIT_IN_STATIC_BLOCK);
            } else if (!fieldVar->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
                fieldVar->AddFlag(VariableFlags::INITIALIZED);
            }
        } else {
            ES2PANDA_ASSERT(GetContext()->diagnosticEngine->IsAnyError());
            auto *checker = GetContext()->GetChecker();
            prop->SetTsType(checker->GlobalTypeError());
            prop->Id()->SetTsType(checker->GlobalTypeError());
        }
    }

    for (auto *stmt : classDef->Body()) {
        if (stmt->IsClassProperty()) {
            continue;
        }
        ResolveReference(stmt);
    }
}

void Binder::AddFunctionThisParam(ir::ScriptFunction *func)
{
    auto paramScopeCtx = LexicalScope<FunctionParamScope>::Enter(this, func->Scope()->ParamScope());
    auto *thisParam = AddMandatoryParam(MANDATORY_PARAM_THIS);
    ES2PANDA_ASSERT(thisParam != nullptr);
    thisParam->Declaration()->BindNode(thisParam_);
}

void Binder::ThrowRedeclarationError(const lexer::SourcePosition &pos, const Variable *const var,
                                     const Variable *const variable, util::StringView localName)
{
    const bool isNamespace = var->Declaration()->Node()->IsClassDefinition() &&
                             var->Declaration()->Node()->AsClassDefinition()->IsNamespaceTransformed();
    const auto type = isNamespace                                       ? "Namespace"
                      : var->Declaration()->Node()->IsClassDefinition() ? "Class"
                      : var->Declaration()->IsFunctionDecl()            ? "Function"
                                                                        : "Variable";

    if (variable->Declaration()->Type() == var->Declaration()->Type()) {
        ThrowError(pos, diagnostic::DUPLICATE_IMPORTED_DECLARATION, {type, localName});
    } else {
        ThrowError(pos, diagnostic::IMPORT_DECLARATION_KIND_CONFLICT, {type, localName});
    }
}

template <typename Visitor>
static void ForEachExportedType(const parser::Program *program, Visitor visit)
{
    auto *scope = program->GlobalScope();
    for (const auto &[name, var] : scope->Bindings()) {
        auto *node = var->Declaration()->Node();
        if (!util::Helpers::IsGlobalVar(var) && !scope->IsForeignBinding(name) && ir::IsExported(node)) {
            visit(name, var);
        }
    }
}

static Variable *FindModuleBinding(parser::Program *program, util::StringView name, const ir::AstNode *alias = nullptr)
{
    if (alias != nullptr) {
        // An export list can name an explicit import, but not a name from the prelude.
        auto const &bindings = program->GlobalScope()->Bindings();
        if (auto it = bindings.find(name); it != bindings.end()) {
            auto *decl = it->second->Declaration();
            if (decl->IsModuleNamespaceDecl()) {
                auto *path = decl->AsModuleNamespaceDecl();
                // Export the module itself, never the importing unit's additional paths.
                return path->Target() != nullptr ? it->second : path->Namespace();
            }
            return it->second;
        }
    }
    auto *global = program->GlobalClassScope();
    const Scope *scopes[] = {program->GlobalScope(), global->StaticMethodScope(), global->StaticDeclScope(),
                             global->StaticFieldScope()};
    for (const auto *scope : scopes) {
        const auto &bindings = scope->Bindings();
        if (auto it = bindings.find(name); it != bindings.end()) {
            if (scope == program->GlobalScope() && program->GlobalScope()->IsForeignBinding(name)) {
                continue;
            }
            return it->second;
        }
    }
    return nullptr;
}

Variable *Binder::FindDefaultExport(parser::Program *program)
{
    auto name = program->Exports().defaultName;
    return FindModuleBinding(program, name.Empty() ? compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY : name);
}

using ExportBindings = std::map<util::StringView, Variable *>;

struct ModulePath;

// Only the import pass shares this lookup across modules. Local imports can
// still acquire bindings during that pass, so an alias is always followed
// afresh. Plain wildcard paths depend only on the declared exports.
struct Binder::ExportLookup {
    explicit ExportLookup(Binder *owner) : binder(owner) {}

    std::pair<Variable *, const ir::AstNode *> Find(parser::Program *program, util::StringView name);

    void Validate(const parser::ModuleExports::Named &named, const ClassScope *ns = nullptr);
    void ValidateForwarded(ExportBindings &exported, ir::ImportDeclaration *edge);

    void InstallImports(GlobalScope *scope, parser::Program *program);
    Variable *PublicMember(LocalVariable *owner, util::StringView name);
    LocalVariable *ResolvePath(GlobalScope *scope, const ModulePath &path, Variable *existing);

    struct Wildcards {
        std::vector<parser::Program *> targets;
        std::unordered_map<util::StringView, Variable *> resolved;
    };

    Wildcards &GetWildcards(parser::Program *program)
    {
        auto [it, inserted] = wildcards.try_emplace(program);
        auto &result = it->second;
        if (inserted) {
            for (auto *edge : program->Exports().wildcards) {
                result.targets.push_back(binder->GetExternalProgram(edge));
            }
        }
        return result;
    }

    Binder *binder;
    std::unordered_map<parser::Program *, Wildcards> wildcards;
};

// A re-export changes the requested name only on its own edge. Reaching the
// same module with a different name can still lead to a distinct declaration.
// Lookup must never install bindings in an intermediate module.
std::pair<Variable *, const ir::AstNode *> Binder::ExportLookup::Find(parser::Program *program, util::StringView name)
{
    struct Request {
        parser::Program *target;
        util::StringView imported;
        const ir::AstNode *specifier;
    };
    std::vector<Request> pending;
    std::set<std::pair<parser::Program *, util::StringView>> visited;
    Wildcards *root = nullptr;
    // A private or default declaration is useful for a missing import diagnostic,
    // but does not hide a public name forwarded by a wildcard.
    Variable *hidden = nullptr;
    const ir::AstNode *reexport = nullptr;
    while (program != nullptr) {
        const auto &aliases = program->Exports().aliases;
        auto found = aliases.find(name);
        const auto *alias = found == aliases.end() ? nullptr : found->second.declaration;
        if (alias != nullptr) {
            root = nullptr;
        }
        if (alias != nullptr && alias->IsImportNamespaceSpecifier()) {
            auto *binding = alias->AsImportNamespaceSpecifier()->Local()->Variable();
            return {binding, reexport != nullptr ? reexport : alias};
        }
        bool forwarded = alias != nullptr && alias->IsImportDeclaration();
        auto local = alias == nullptr ? name : found->second.local;
        auto *variable = forwarded ? nullptr : FindModuleBinding(program, local, alias);
        if (variable == nullptr && !forwarded && local == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
            variable = FindDefaultExport(program);
        }
        if (variable != nullptr) {
            if (alias != nullptr || ir::IsExported(variable->Declaration()->Node()) ||
                name == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
                if (root != nullptr) {
                    root->resolved.emplace(name, variable);
                }
                return {variable, reexport != nullptr ? reexport : alias};
            }
            if (visited.empty()) {
                hidden = variable;
            }
        }
        if (alias == nullptr && name != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY &&
            !program->Exports().wildcards.empty() && visited.emplace(program, name).second) {
            auto &stars = GetWildcards(program);
            if (visited.size() == 1) {
                root = &stars;
                if (auto match = root->resolved.find(name); match != root->resolved.end()) {
                    return {match->second, nullptr};
                }
            }
            for (auto it = stars.targets.rbegin(); it != stars.targets.rend(); ++it) {
                pending.push_back({*it, name, reexport});
            }
        } else if (alias != nullptr && visited.emplace(program, name).second) {
            if (forwarded) {
                pending.push_back({binder->GetExternalProgram(alias->AsImportDeclaration()), local, alias});
            } else {
                // In a cycle the local import may not have a binding yet.
                auto *spec = found->second.importSpecifier;
                if (spec != nullptr && !spec->IsImportNamespaceSpecifier() && !spec->IsImportDeclaration()) {
                    auto source = spec->IsImportDefaultSpecifier() ? compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY
                                                                   : spec->AsImportSpecifier()->Imported()->Name();
                    auto *target = binder->GetExternalProgram(spec->Parent()->AsImportDeclaration());
                    pending.push_back({target, source, alias});
                }
            }
        }
        if (pending.empty()) {
            break;
        }
        program = pending.back().target;
        name = pending.back().imported;
        reexport = pending.back().specifier;
        pending.pop_back();
    }
    return {hidden, nullptr};
}

// Collect requests before resolving any prefix. In particular, a parent
// imported later must supply exactly the same members as one imported first.
struct ModulePath {
    using Forest = std::map<util::StringView, ModulePath>;

    static void Add(Forest &roots, parser::Program *program, ir::AstNode *origin)
    {
        auto qualified = program->ModuleName();
        auto *level = &roots;
        for (size_t start = 0;;) {
            auto end = qualified.find('.', start);
            auto component = qualified.substr(start, end - start);
            auto &path = (*level)[component];
            path.name = component;
            path.fullName = qualified.substr(0, end);
            if (origin->IsImportDeclaration()) {
                path.request = origin->AsImportDeclaration();
            }
            if (path.origin == nullptr) {
                path.origin = origin;
            }
            if (end == std::string_view::npos) {
                if (path.target == nullptr) {
                    path.origin = origin;
                    path.target = program;
                }
                return;
            }
            start = end + 1;
            level = &path.children;
        }
    }

    util::StringView name;
    util::StringView fullName;
    ir::ImportDeclaration *request {};
    ir::AstNode *origin {};
    parser::Program *target {};
    Forest children;
};

static LocalVariable *NewModuleBinding(Binder *binder, GlobalScope *scope, const ModulePath &path,
                                       parser::Program *target, ModuleNamespaceDecl::Children children = {},
                                       LocalVariable *base = nullptr)
{
    auto *arena = binder->Allocator();
    auto *decl = arena->New<ModuleNamespaceDecl>(path.name, path.origin, path.fullName, target, children, base);
    auto *binding = arena->New<LocalVariable>(decl, VariableFlags::READONLY | VariableFlags::NAMESPACE);
    binding->SetScope(scope);
    return binding;
}

static parser::Program *ModuleTarget(const Variable *binding)
{
    if (binding == nullptr || !binding->Declaration()->IsModuleNamespaceDecl()) {
        return nullptr;
    }
    return binding->Declaration()->AsModuleNamespaceDecl()->Target();
}

Variable *Binder::ExportLookup::PublicMember(LocalVariable *owner, util::StringView name)
{
    if (owner == nullptr) {
        return nullptr;
    }
    if (auto *module = ModuleTarget(owner)) {
        auto [variable, alias] = Find(module, name);
        if (variable != nullptr && (alias != nullptr || ir::IsExported(variable->Declaration()->Node()))) {
            return variable;
        }
        return nullptr;
    }
    auto *ns = owner->Declaration()->Node()->AsClassDefinition();
    auto *member = ns->Scope()->FindLocal(name, ResolveBindingOptions::ALL);
    return member != nullptr && ir::IsExported(member->Declaration()->Node()) ? member : nullptr;
}

// Record names are assigned later. Compare the declaring owners directly
// so a forwarded namespace cannot acquire a child under an unrelated name.
static bool DefinesNamespace(const ir::AstNode *node, std::string_view path)
{
    if (!node->IsClassDefinition() || !node->AsClassDefinition()->IsNamespaceTransformed()) {
        return false;
    }
    for (auto *owner = node; owner != nullptr; owner = owner->Parent()) {
        if (owner->IsModule()) {
            return path == owner->AsModule()->Program()->ModuleName();
        }
        if (!owner->IsClassDefinition() || owner->AsClassDefinition()->IsGlobal()) {
            continue;
        }
        auto end = path.rfind('.');
        if (end == std::string_view::npos ||
            path.substr(end + 1) != owner->AsClassDefinition()->Ident()->Name().Utf8()) {
            return false;
        }
        path = path.substr(0, end);
    }
    return false;
}

LocalVariable *Binder::ExportLookup::ResolvePath(GlobalScope *scope, const ModulePath &path, Variable *existing)
{
    LocalVariable *base = nullptr;
    if (existing != nullptr) {
        // Only a definition at this very prefix can contribute children.
        auto *module = ModuleTarget(existing);
        auto *node = existing->Declaration()->Node();
        bool const sameModule = module != nullptr && module->HasModuleDeclaration() &&
                                module->ModuleName() == path.fullName.Utf8() &&
                                (path.target == nullptr || path.target == module);
        bool const nested = DefinesNamespace(node, path.fullName.Utf8());
        if (nested && path.target != nullptr) {
            // CheckModuleNames diagnoses this even for hidden definitions.
            return nullptr;
        }
        if (!sameModule && !nested) {
            auto *site = path.request != nullptr ? path.request->Source() : path.origin;
            binder->ThrowError(site->Start(), diagnostic::IDENTIFIER_REDECLARED, {path.fullName});
            return nullptr;
        }
        base = existing->AsLocalVariable();
    } else if (path.target != nullptr) {
        base = NewModuleBinding(binder, scope, path, path.target);
    }
    if (path.children.empty()) {
        return base;
    }

    auto **children = binder->Allocator()->New<LocalVariable *[]>(path.children.size());
    size_t count = 0;
    for (auto const &[name, descendant] : path.children) {
        auto *child = ResolvePath(scope, descendant, PublicMember(base, name));
        if (child != nullptr) {
            children[count++] = child;
        }
    }
    return NewModuleBinding(binder, scope, path, nullptr, {children, count}, base);
}

void Binder::ExportLookup::InstallImports(GlobalScope *scope, parser::Program *program)
{
    ModulePath::Forest paths;
    if (program != nullptr) {
        if (program->HasModuleDeclaration()) {
            ModulePath::Add(paths, program, program->Ast());
        }
        for (auto *stmt : program->Ast()->Statements()) {
            if (!stmt->IsImportDeclaration()) {
                continue;
            }
            auto *import = stmt->AsImportDeclaration();
            if (!import->IsModuleImport()) {
                binder->BuildImportDeclaration(import, *this);
                continue;
            }
            auto *target = binder->GetExternalProgram(import);
            if (target == nullptr) {
                continue;
            }
            if (!target->HasModuleDeclaration()) {
                binder->ThrowError(import->Source()->Start(), diagnostic::IMPORTED_MODULE_NAME_REQUIRED,
                                   {target->FileNameWithExtension()});
                continue;
            }
            ModulePath::Add(paths, target, import);
        }
        if (paths.empty()) {
            return;
        }
    }

    // The prelude owns its paths. Only rebuild a shared prefix when a
    // compilation unit also contributes a path under that root.
    for (auto *target : binder->GetContext()->parser->GetImportPathManager()->Prelude()) {
        auto name = target->ModuleName();
        if (!target->HasModuleDeclaration() || name == "arkruntime") {
            continue;
        }
        if (program == nullptr || paths.count(name.substr(0, name.find('.'))) != 0) {
            ModulePath::Add(paths, target, target->Ast());
        }
    }
    for (auto const &[name, path] : paths) {
        auto *existing = scope->Scope::FindLocal(name, ResolveBindingOptions::ALL);
        if (existing == nullptr && program != nullptr) {
            existing = program->GlobalClassScope()->FindLocal(name, ResolveBindingOptions::ALL);
        }
        if (existing != nullptr && path.request == nullptr) {
            continue;  // A local name hides the implicit path.
        }
        if (auto *binding = ResolvePath(scope, path, existing)) {
            scope->InsertOrAssignBinding(name, binding);
        }
    }
}

// A successful lookup through an explicit export supplies its own
// spelling. A direct lookup can also return a private declaration so
// that both imports and re-exports diagnose the missing publication.
static bool CheckImportAccess(Binder *binder, const ir::ImportDeclaration *import, const ir::Identifier *name,
                              const ir::AstNode *declaration, const ir::AstNode *published)
{
    if (published != nullptr || ir::IsExported(declaration)) {
        return true;
    }
    if (ir::IsDefaultExported(declaration)) {
        if (name->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
            return true;
        }
        binder->ThrowError(import->Start(), diagnostic::DEFAULT_EXPORT_AS_NAMED_IMPORT);
    } else if (ir::HasExportAlias(declaration)) {
        binder->ThrowError(name->Start(), diagnostic::IMPORTED_NAME_NOT_FOUND, {name->Name()});
    } else {
        binder->ThrowError(import->Start(), diagnostic::IMPORT_OF_UNEXPORTED_NAME, {name->Name()});
    }
    return false;
}

bool Binder::DetectNameConflict(const util::StringView localName, Variable *const var, Variable *const otherVar,
                                ir::Identifier const *local)
{
    if (otherVar == nullptr || var == otherVar ||
        (ModuleTarget(var) != nullptr && ModuleTarget(var) == ModuleTarget(otherVar))) {
        return false;
    }

    if (var->Declaration()->IsFunctionDecl() && otherVar->Declaration()->IsFunctionDecl()) {
        ThrowError(local->Start(), diagnostic::OVERLOADS_IN_DIFFERENT_SCOPES);
        return true;
    }

    bool isAmbient = var->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::DECLARE) && !otherVar->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::DECLARE);
    if (isAmbient) {
        return false;
    }

    ThrowRedeclarationError(local->Start(), var, otherVar, localName);
    return true;
}

void Binder::BindNamedImport(ir::ImportSpecifier *importSpecifier, const ir::ImportDeclaration *import, Variable *var,
                             const ir::AstNode *exportNode)
{
    auto imported = importSpecifier->Imported()->Name();
    if (var == nullptr) {
        ThrowError(importSpecifier->Start(), diagnostic::IMPORTED_NAME_NOT_FOUND, {imported});
        return;
    }

    auto *local = importSpecifier->Local();
    auto *node = var->Declaration()->Node();
    if (!CheckImportAccess(this, import, importSpecifier->Imported(), node, exportNode)) {
        return;
    }

    if (var->Declaration()->Node()->IsAnnotationDeclaration() &&
        var->Declaration()->Node()->AsAnnotationDeclaration()->GetBaseName()->Name() != local->Name()) {
        ThrowError(import->Start(), diagnostic::RENAMED_ANNOTATION, {var->Declaration()->Name()});
        return;
    }

    importSpecifier->Imported()->SetVariable(var);
    InstallImport(local, var);
}

void Binder::InstallImport(ir::Identifier *local, Variable *var)
{
    local->SetVariable(var);
    const auto &localName = local->Name();
    auto *global = Program()->GlobalClassScope()->FindLocal(localName, ResolveBindingOptions::ALL);
    auto *previous = TopScope()->Scope::FindLocal(localName, ResolveBindingOptions::ALL);
    if (DetectNameConflict(localName, var, global, local) || DetectNameConflict(localName, var, previous, local)) {
        return;
    }
    // Ambient annotations are compared with the local definition via its
    // name binding. Other declarations must keep the implementation local.
    if (var->Declaration()->IsAnnotationDecl()) {
        TopScope()->InsertOrAssignForeignBinding(localName, var);
    } else {
        TopScope()->InsertForeignBinding(localName, var);
    }
}

void Binder::BindDefaultImport(parser::Program *importedProgram, ir::ImportDefaultSpecifier *importDefaultSpecifier,
                               const ir::ImportDeclaration *import, ExportLookup &lookup)
{
    auto *local = importDefaultSpecifier->Local();
    auto *var = lookup.Find(importedProgram, compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY).first;
    if (var != nullptr) {
        InstallImport(local, var);
        return;
    }
    ThrowError(import->Start(), diagnostic::MISSING_DEFAULT_EXPORT);
}

parser::Program *Binder::GetExternalProgram(const ir::ImportDeclaration *import)
{
    auto *target = import->Target();
    if (target == nullptr || !target->IsDeclarationModule()) {
        return target;
    }
    // A later source import can supply the implementation of this contract.
    const auto &info = target->GetImportInfo();
    auto *program = GetContext()->parser->GetImportPathManager()->SearchResolved(info);
    if (program == nullptr) {
        ThrowError(import->Start(), diagnostic::IMPORTED_MODULE_NOT_FOUND, {info.ResolvedSource()});
    }
    return program;
}

void Binder::HandleCustomNodes(ir::AstNode *childNode)
{
    switch (childNode->Type()) {
        case ir::AstNodeType::TYPE_REFERENCE: {
            return BuildTypeReference(childNode->AsTypeReference());
        }
        case ir::AstNodeType::TS_INTERFACE_DECLARATION: {
            return BuildInterfaceDeclaration(childNode->AsTSInterfaceDeclaration());
        }
        case ir::AstNodeType::TS_ENUM_DECLARATION: {
            return ResolveEnumDeclaration(childNode->AsTSEnumDeclaration());
        }
        case ir::AstNodeType::EXPORT_NAMED_DECLARATION:
        case ir::AstNodeType::REEXPORT_STATEMENT:
            // ValidateReexports resolves forwarded names without installing
            // the nested import's bindings in the current module.
            return;
        case ir::AstNodeType::IMPORT_DECLARATION: {
            ExportLookup lookup(this);
            return BuildImportDeclaration(childNode->AsImportDeclaration(), lookup);
        }
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            return BuildMemberExpression(childNode->AsMemberExpression());
        }
        case ir::AstNodeType::METHOD_DEFINITION: {
            return BuildMethodDefinition(childNode->AsMethodDefinition());
        }
        case ir::AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION: {
            return BuildNewClassInstanceExpression(childNode->AsNewClassInstanceExpression());
        }
        case ir::AstNodeType::FUNCTION_TYPE: {
            return BuildSignatureDeclarationBaseParams(childNode);
        }
        case ir::AstNodeType::OBJECT_EXPRESSION: {
            return BuildObjectExpression(childNode->AsObjectExpression());
        }
        case ir::AstNodeType::ANNOTATION_USAGE: {
            return BuildAnnotationUsage(childNode->AsAnnotationUsage());
        }
        case ir::AstNodeType::ANNOTATION_DECLARATION: {
            BuildAnnotationDeclaration(childNode->AsAnnotationDeclaration());
            break;
        }
        default: {
            return ResolveReferences(childNode);
        }
    }
}

static void AppendSignatureName(checker::Signature const *signature, std::stringstream &stream)
{
    checker::RuntimeTypeQuery runtime(signature->Domain());
    stream << compiler::Signatures::MANGLE_BEGIN;
    for (auto *parameter : signature->Params()) {
        stream << runtime.Get(parameter->TsType()).name << compiler::Signatures::MANGLE_SEPARATOR;
    }
    if (signature->RestVar() != nullptr) {
        stream << runtime.Get(signature->RestVar()->TsType()).name << compiler::Signatures::MANGLE_SEPARATOR;
    }
    // Names use value descriptors, including N for never. Return metadata
    // separately records the declaration's nonreturning convention.
    stream << runtime.Get(signature->ReturnType()).name << compiler::Signatures::MANGLE_SEPARATOR;
}

void Binder::BuildFunctionName(const ir::ScriptFunction *func) const
{
    auto *funcScope = func->Scope();

    std::stringstream ss;
    ES2PANDA_ASSERT(func->IsArrow() || !funcScope->Name().Empty());
    ss << funcScope->Name() << compiler::Signatures::METHOD_SEPARATOR;

    const auto *signature = func->Signature();
    const auto funcName = util::Helpers::FunctionName(Allocator(), func);

    if (func->IsStaticBlock()) {
        ss << compiler::Signatures::CCTOR;
    } else if (func->IsConstructor() && funcName.Is(compiler::Signatures::CONSTRUCTOR_NAME)) {
        ss << compiler::Signatures::CTOR;
    } else if (func->IsGetterOrSetter()) {
        ss << util::NameMangler::MethodName(func, funcName);
    } else {
        ss << funcName;
    }

    AppendSignatureName(signature, ss);
    auto newName = ss.str();
    if (funcScope->InternalName().Utf8() == newName) {
        return;
    }
    funcScope->BindInternalName(util::UString(newName, Allocator()).View());
}

void Binder::InitImplicitThisParam()
{
    thisParam_ = Allocator()->New<ir::Identifier>("this", Allocator());
}

// Install recovery bindings only after all imports have had a chance to bind.
static void RecoverImports(Binder *binder, ir::ImportDeclaration *import)
{
    auto *scope = binder->TopScope();
    auto *error = binder->GetContext()->GetChecker()->GlobalTypeError();
    for (auto *spec : import->Specifiers()) {
        auto *local = ir::ImportBinding(spec);
        if (local == nullptr || local->Variable() != nullptr ||
            scope->FindLocal(local->Name(), ResolveBindingOptions::ALL) != nullptr) {
            continue;
        }
        auto *decl = binder->Allocator()->New<ImportDecl>(local->Name(), spec);
        auto *var = binder->Allocator()->New<LocalVariable>(decl, VariableFlags::READONLY | VariableFlags::INITIALIZED);
        var->SetScope(scope);
        var->SetTsType(error);
        scope->InsertBinding(local->Name(), var);
        local->SetVariable(var);
        local->SetTsType(error);
    }
}

static void TraverseAST(Binder *binder)
{
    for (auto *stmt : binder->Program()->Ast()->Statements()) {
        if (!stmt->IsImportDeclaration()) {
            binder->ResolveReference(stmt);
        } else if (binder->GetContext()->diagnosticEngine->IsAnyError()) {
            RecoverImports(binder, stmt->AsImportDeclaration());
        }
    }
}

// A module and a type in another module can claim the same descriptor.
// Check all bound names before the emitter merges external dependencies.
static void CheckModuleNames(Binder *binder)
{
    std::unordered_set<std::string_view> modules {binder->Program()->ModuleName()};
    // A project build emits every implementation, one compiler invocation
    // per output. A single input uses the same index only to find providers.
    auto *project = binder->GetContext()->project;
    auto *externalDecls = binder->Program()->GetExternalDecls();
    externalDecls->Visit([&modules](auto *program) { modules.insert(program->ModuleName()); });
    const auto check = [&](util::StringView name, const ir::Identifier *id) {
        if (modules.count(name.Utf8()) != 0 || (project != nullptr && project->HasImplementation(name.Utf8()))) {
            binder->ThrowError(id->Start(), diagnostic::IDENTIFIER_REDECLARED, {name});
        }
    };
    const auto checkTable = [&](const RecordTable &table) {
        for (auto *cls : table.ClassDefinitions()) {
            if (!cls->IsGlobal()) {
                check(cls->InternalName(), cls->Ident());
            }
        }
        for (auto *iface : table.InterfaceDeclarations()) {
            check(iface->InternalName(), iface->Id());
        }
        for (auto *annotation : table.AnnotationDeclarations()) {
            check(annotation->InternalName(), annotation->GetBaseName());
        }
    };
    checkTable(binder->Program()->Records());
    externalDecls->Visit([&checkTable](auto *program) { checkTable(program->Records()); });
}

void Binder::CheckPreludeConflicts()
{
    // Only types introduced by wildcard imports reserve their names. Top-level
    // functions and fields are members of the module class and may be shadowed.
    auto *global = Program()->GlobalClassScope();
    const Scope *scopes[] = {global->TypeAliasScope(), global->StaticDeclScope(), global->StaticFieldScope(),
                             global->StaticMethodScope(), global->InstanceDeclScope(), global->InstanceFieldScope(),
                             global->InstanceMethodScope()};
    for (auto *scope : scopes) {
        for (const auto &[name, local] : scope->Bindings()) {
            auto *imported = TopScope()->Prelude()->FindLocal(name, ResolveBindingOptions::ALL);
            if (imported == nullptr || imported == local || imported->Declaration()->IsModuleNamespaceDecl() ||
                imported->Declaration()->IsFunctionDecl() || imported->Declaration()->Node()->IsClassProperty()) {
                continue;
            }
            ThrowRedeclarationError(local->Declaration()->Node()->Start(), imported, local, name);
        }
    }
}

GlobalScope *Binder::BuildPrelude()
{
    auto *scope = Allocator()->New<GlobalScope>(Allocator());
    for (auto *program : GetContext()->parser->GetImportPathManager()->Prelude()) {
        if (program->ModuleName() != "arkruntime") {
            for (auto [name, variable] : GetNamedExports(program)) {
                scope->InsertForeignBinding(name, variable);
            }
            continue;
        }
        // Only generated code can name these runtime bindings.
        auto add = [&](util::StringView name) {
            auto *variable = ExportLookup(this).Find(program, name).first;
            if (variable == nullptr) {
                ThrowError(program->Ast()->Start(), diagnostic::IMPORTED_NAME_NOT_FOUND, {name});
                return;
            }
            scope->InsertForeignBinding(compiler::ArkruntimeImportName(name, Allocator()), variable);
        };
        add("stub");
        add("annotation");
        for (auto name : compiler::Signatures::ARKRUNTIME_CLASS_IMPORTS) {
            add(util::StringView(name));
        }
    }
    ExportLookup(this).InstallImports(scope, nullptr);
    return scope;
}

void Binder::BindImports(GlobalScope *prelude)
{
    ExportLookup lookup(this);
    const auto bind = [this, prelude, &lookup](parser::Program *program) {
        if (program->IsASTLowered()) {
            return;
        }
        GlobalScopeContext scope(this, program);
        TopScope()->SetPrelude(prelude);
        CheckPreludeConflicts();
        // Namespace bindings already exist so that a cyclic re-export can
        // refer to them. The module's own declarations are now complete.
        for (auto const &[name, binding] : TopScope()->Bindings()) {
            if (!binding->Declaration()->IsModuleNamespaceDecl()) {
                continue;
            }
            if (auto *local = program->GlobalClassScope()->FindLocal(name, ResolveBindingOptions::ALL)) {
                ThrowError(local->Declaration()->Node()->Start(), diagnostic::IDENTIFIER_REDECLARED, {name});
            }
        }
        lookup.InstallImports(TopScope(), program);
    };
    Program()->GetExternalDecls()->Visit(bind);
    bind(Program());
}

void Binder::BuildProgram()
{
    Program()->Records().Clear();
    // Make every module's imports visible before resolving any signatures.
    BindImports(BuildPrelude());
    auto *externals = Program()->GetExternalDecls();
    externals->Visit([this](auto *program) { BuildExternalProgram(program); });
    TraverseAST(this);
    CheckModuleNames(this);
    ValidateExports();
}

void Binder::BuildExternalProgram(parser::Program *extProgram)
{
    GlobalScopeContext global(this, extProgram);
    if (!extProgram->IsASTLowered()) {
        extProgram->Records().Clear();
        TraverseAST(this);
    }
    ValidateExports();
}

void Binder::BuildNewClassInstanceExpression(ir::NewClassInstanceExpression *classInstance)
{
    ResolveReference(classInstance->GetTypeRef());

    for (auto *arg : classInstance->GetArguments()) {
        ResolveReference(arg);
    }
}

void Binder::BuildImportDeclaration(ir::ImportDeclaration *decl, ExportLookup &lookup)
{
    if (!decl->IsValid() || decl->Specifiers().empty()) {
        return;
    }

    auto *program = GetExternalProgram(decl);
    if (program == nullptr || program->Ast() == nullptr || program->Ast()->Scope() == nullptr) {
        return;
    }
    for (auto *specifier : decl->Specifiers()) {
        if (specifier->IsImportSpecifier()) {
            auto *named = specifier->AsImportSpecifier();
            auto [variable, exportNode] = lookup.Find(program, named->Imported()->Name());
            BindNamedImport(named, decl, variable, exportNode);
        } else if (specifier->IsImportDefaultSpecifier()) {
            BindDefaultImport(program, specifier->AsImportDefaultSpecifier(), decl, lookup);
        }
    }
}

// Enumerate each spelling once, then use the same lookup as a named import.
std::map<util::StringView, Variable *> Binder::GetNamedExports(parser::Program *target)
{
    ExportLookup lookup(this);
    std::vector<parser::Program *> pending {target};
    std::unordered_set<parser::Program *> visited;
    std::map<util::StringView, Variable *> names;
    while (!pending.empty()) {
        auto *program = pending.back();
        pending.pop_back();
        if (program == nullptr || !visited.insert(program).second) {
            continue;
        }
        ForEachExportedType(program, [&](auto name, auto *) { names.try_emplace(name); });
        auto *global = program->GlobalClassScope();
        for (auto *scope : {global->StaticFieldScope(), global->StaticMethodScope()}) {
            for (auto const &[name, variable] : scope->Bindings()) {
                auto *node = variable->Declaration()->Node();
                if (ir::IsExported(node)) {
                    names.try_emplace(name);
                }
            }
        }
        for (auto const &[name, alias] : program->Exports().aliases) {
            if (name != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
                names.try_emplace(name);
            }
        }
        if (!program->Exports().wildcards.empty()) {
            const auto &targets = lookup.GetWildcards(program).targets;
            pending.insert(pending.end(), targets.begin(), targets.end());
        }
    }

    for (auto it = names.begin(); it != names.end();) {
        auto [variable, alias] = lookup.Find(target, it->first);
        if (variable == nullptr || (alias == nullptr && !ir::IsExported(variable->Declaration()->Node()))) {
            it = names.erase(it);
        } else {
            it->second = variable;
            ++it;
        }
    }
    return names;
}

static bool SameExport(const Variable *left, const Variable *right)
{
    if (left == right) {
        return true;
    }
    return ModuleTarget(left) != nullptr && ModuleTarget(left) == ModuleTarget(right);
}

static util::StringView ExportSpelling(util::StringView name)
{
    return name == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY ? util::StringView("default") : name;
}

static void RecordExport(Binder *binder, ExportBindings &exported, const ir::Identifier *name, Variable *variable)
{
    if (variable == nullptr || (variable->TsType() != nullptr && variable->TsType()->IsTypeError())) {
        return;
    }
    if (variable->Declaration()->IsAnnotationDecl() && variable->Declaration()->Name() != name->Name()) {
        binder->ThrowError(name->Start(), diagnostic::RENAMED_ANNOTATION, {variable->Declaration()->Name()});
        return;
    }
    auto [it, inserted] = exported.emplace(name->Name(), variable);
    if (inserted) {
        return;
    }
    auto spelling = ExportSpelling(name->Name());
    if (!SameExport(it->second, variable)) {
        binder->ThrowError(name->Start(), diagnostic::AMBIGUOUS_EXPORT, {spelling});
    } else {
        binder->GetContext()->diagnosticEngine->LogDiagnostic(diagnostic::DUPLICATE_EXPORT,
                                                              util::DiagnosticMessageParams {spelling}, name->Start());
    }
}

static void ValidateLocalExports(Binder *binder, ExportBindings &exported, const ir::ExportNamedDeclaration *clause,
                                 const ClassScope *ns = nullptr)
{
    for (auto *spec : clause->Specifiers()) {
        auto *source = spec->Local();
        auto *name = spec->Exported();
        if (source->IsErrorPlaceHolder() || name->IsErrorPlaceHolder()) {
            continue;
        }
        auto *var = ns == nullptr ? FindModuleBinding(binder->Program(), source->Name(), clause)
                                  : ns->FindLocal(source->Name(), ResolveBindingOptions::ALL);
        if (var == nullptr) {
            binder->ThrowError(source->Start(), diagnostic::MISSING_EXPORT_BINDING, {ExportSpelling(source->Name())});
            continue;
        }
        source->SetVariable(var);
        if (!spec->IsDefaultExport() && !ir::IsDefaultExported(clause)) {
            RecordExport(binder, exported, name, var);
        }
    }
}

void Binder::ExportLookup::ValidateForwarded(ExportBindings &exported, ir::ImportDeclaration *edge)
{
    for (auto *spec : edge->Specifiers()) {
        if (spec->IsImportNamespaceSpecifier()) {
            auto *name = spec->AsImportNamespaceSpecifier()->Local();
            if (!name->Name().Empty()) {
                RecordExport(binder, exported, name, name->Variable());
            }
            continue;
        }
        if (!spec->IsImportSpecifier()) {
            continue;
        }
        auto *imported = spec->AsImportSpecifier()->Imported();
        auto *name = spec->AsImportSpecifier()->Local();
        auto [var, alias] = Find(binder->GetExternalProgram(edge), imported->Name());
        if (var == nullptr) {
            binder->ThrowError(imported->Start(), diagnostic::MISSING_REEXPORT_TARGET,
                               {ExportSpelling(imported->Name())});
            continue;
        }
        auto *node = var->Declaration()->Node();
        if (!CheckImportAccess(binder, edge, imported, node, alias)) {
            continue;
        }
        imported->SetVariable(var);
        name->SetVariable(var);
        RecordExport(binder, exported, name, var);
    }
}

void Binder::ExportLookup::Validate(const parser::ModuleExports::Named &named, const ClassScope *ns)
{
    ExportBindings exported;
    for (auto name : named.direct) {
        auto *own = ns == nullptr ? FindModuleBinding(binder->Program(), name)
                                  : ns->FindLocal(name, ResolveBindingOptions::ALL);
        if (own != nullptr) {
            exported.emplace(name, own);
        }
    }
    for (auto *clause : named.clauses) {
        if (clause->IsExportNamedDeclaration()) {
            ValidateLocalExports(binder, exported, clause->AsExportNamedDeclaration(), ns);
        } else {
            ValidateForwarded(exported, clause->AsReExportDeclaration()->Import());
        }
    }
}

void Binder::ValidateExports()
{
    auto const &exports = Program()->Exports();
    ExportLookup lookup(this);
    for (auto const &[owner, named] : exports.namespaceExports) {
        if (owner->Scope() != nullptr) {
            lookup.Validate(named, owner->Scope()->AsClassScope());
        }
    }
    lookup.Validate(exports.named);

    auto const &wildcards = exports.wildcards;
    // Explicit exports take precedence regardless of source order. Only
    // competing wildcards can make a remaining name ambiguous.
    if (wildcards.size() < 2) {
        return;
    }
    ExportBindings exported;
    for (auto *edge : wildcards) {
        for (auto [name, variable] : GetNamedExports(GetExternalProgram(edge))) {
            auto [it, inserted] = exported.emplace(name, variable);
            if (inserted || SameExport(it->second, variable) || exports.aliases.count(name) != 0) {
                continue;
            }
            auto *local = FindModuleBinding(Program(), name);
            if (local == nullptr || !ir::IsExported(local->Declaration()->Node())) {
                ThrowError(edge->Start(), diagnostic::AMBIGUOUS_WILDCARD_REEXPORT, {name});
            }
        }
    }
}

void Binder::ThrowError(const lexer::SourcePosition &pos, const diagnostic::DiagnosticKind &kind,
                        const util::DiagnosticMessageParams &params) const
{
    GetContext()->diagnosticEngine->LogDiagnostic(kind, params, pos);
}

bool Binder::IsGlobalIdentifier([[maybe_unused]] const util::StringView &str) const
{
    return false;
}

}  // namespace ark::es2panda::varbinder
