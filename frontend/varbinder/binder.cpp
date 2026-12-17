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
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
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
#include "util/arktsconfig.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <unordered_set>

namespace ark::es2panda::varbinder {

void Binder::IdentifierAnalysis()
{
    ES2PANDA_ASSERT(Program()->Ast());
    ES2PANDA_ASSERT(GetScope() == TopScope());
    ES2PANDA_ASSERT(VarScope() == TopScope());

    recordTable_->SetProgram(Program());
    globalRecordTable_->SetClassDefinition(Program()->GlobalClass());

    BuildProgram();

    ES2PANDA_ASSERT(globalRecordTable_->ClassDefinition() == Program()->GlobalClass());
}

void Binder::LookupTypeArgumentReferences(ir::TypeReference *typeRef)
{
    auto *iter = typeRef->Part();
    if (typeRef->HasAnnotations()) {
        for (auto *anno : typeRef->Annotations()) {
            ResolveReference(anno);
        }
    }

    while (iter != nullptr) {
        if (iter->TypeParams() == nullptr) {
            iter = iter->Previous();
            continue;
        }

        ResolveReferences(iter->TypeParams());
        iter = iter->Previous();
    }
}

bool Binder::IsSpecialName(const util::StringView &name)
{
    constexpr std::array SPECIAL_KEYWORDS = {compiler::Signatures::ANY_TYPE_NAME, compiler::Signatures::ANY,
                                             compiler::Signatures::UNDEFINED, compiler::Signatures::NULL_LITERAL};

    constexpr std::array UTILITY_TYPES = {
        compiler::Signatures::FIXED_ARRAY_TYPE_NAME,
        compiler::Signatures::VALUE_ARRAY_TYPE_NAME, compiler::Signatures::AWAITED_TYPE_NAME,
        compiler::Signatures::RETURN_TYPE_TYPE_NAME};

    return std::find(SPECIAL_KEYWORDS.begin(), SPECIAL_KEYWORDS.end(), name.Utf8()) != SPECIAL_KEYWORDS.end() ||
           std::find(UTILITY_TYPES.begin(), UTILITY_TYPES.end(), name.Utf8()) != UTILITY_TYPES.end();
}

static bool IsAnyOrUnknown(Binder *binder, const util::StringView &name, const lexer::SourcePosition &pos)
{
    if (name.Is("any") || name.Is("unknown")) {
        binder->ThrowError(pos, diagnostic::ANY_UNKNOWN_TYPES);
        return true;
    }
    return false;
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
    bool isIdentInStaticMethod = IsInStaticMember(ident);
    bool isVarInStaticMethod = IsInStaticMember(resVar->Declaration()->Node());
    if (isIdentInStaticMethod && !isVarInStaticMethod) {
        varBinder->ThrowError(ident->Start(), diagnostic::STATIC_METHOD_CANNOT_REFERENCE_CLASS_TYPE, {ident->Name()});
    } else {
        ident->SetVariable(resVar);
    }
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

    if (ident->IsErrorPlaceHolder() || IsAnyOrUnknown(this, name, ident->Start())) {
        CreateDummyVariable(this, ident);
        return;
    }

    auto *scope = GetScope();
    while (scope != nullptr) {
        auto options = ResolveBindingOptions::DECLARATION | ResolveBindingOptions::TYPE_ALIASES |
                       ResolveBindingOptions::STATIC_DECLARATION;
        auto res = scope->Find(name, options);
        if (res.variable == nullptr) {
            break;
        }

        switch (res.variable->Declaration()->Node()->Type()) {
            case ir::AstNodeType::CLASS_DECLARATION:
            case ir::AstNodeType::CLASS_DEFINITION:
            case ir::AstNodeType::STRUCT_DECLARATION:
            case ir::AstNodeType::TS_ENUM_DECLARATION:
            case ir::AstNodeType::TS_INTERFACE_DECLARATION:
            case ir::AstNodeType::TS_TYPE_ALIAS_DECLARATION:
            case ir::AstNodeType::ANNOTATION_DECLARATION:
            case ir::AstNodeType::IMPORT_NAMESPACE_SPECIFIER: {
                ident->SetVariable(res.variable);
                return;
            }
            case ir::AstNodeType::TS_TYPE_PARAMETER: {
                CheckAndSetVariableReference(this, ident, res.variable);
                return;
            }
            default: {
                scope = scope->Parent();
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

// export { a as b } value => a, key => b
// value == value and key == key => Warning, value == value and key != key => Ok, value != value and key == key => CTE
bool Binder::AddSelectiveExportAlias(parser::Parser *parser, util::StringView const &path, util::StringView const &key,
                                     ir::Identifier const *valueIdent, ir::AstNode const *decl) noexcept
{
    const util::StringView &value = valueIdent->Name();
    if (auto foundMap = selectiveExportAliasMultimap_->find(path); foundMap != selectiveExportAliasMultimap_->end()) {
        auto inserted = foundMap->second.insert({key, std::make_pair(value, decl)}).second;
        if (UNLIKELY(!inserted && foundMap->second.find(key)->second.first == value)) {
            parser->DiagnosticEngine().LogDiagnostic(diagnostic::DUPLICATE_EXPORT_ALIASES,
                                                     util::DiagnosticMessageParams {key}, valueIdent->Start());
            return true;
        }
        return inserted;
    }

    AliasesByExportedNames map;
    bool insertResult = map.insert({key, std::make_pair(value, decl)}).second;
    selectiveExportAliasMultimap_->insert({path, map});
    return insertResult;
}

util::StringView Binder::FindNameInAliasMap(const util::StringView &pathAsKey, const util::StringView &aliasName)
{
    if (auto relatedMap = selectiveExportAliasMultimap_->find(pathAsKey);
        relatedMap != selectiveExportAliasMultimap_->end()) {
        if (auto item = relatedMap->second.find(aliasName); item != relatedMap->second.end()) {
            return item->second.first;
        }
    }

    return "";
}

std::pair<util::StringView, const ir::AstNode *> Binder::FindNameAndNodeInAliasMap(const util::StringView &pathAsKey,
                                                                                   const util::StringView &aliasName)
{
    if (auto relatedMap = selectiveExportAliasMultimap_->find(pathAsKey);
        relatedMap != selectiveExportAliasMultimap_->end()) {
        if (auto item = relatedMap->second.find(aliasName); item != relatedMap->second.end()) {
            return item->second;
        }
    }

    return std::pair<util::StringView, const ir::AstNode *>("", nullptr);
}

static Scope const *EnclosingCaptureScope(Scope const *scope)
{
    for (; scope != nullptr; scope = scope->Parent()) {
        // Parameters and a function's body have the same capture boundary.
        if (scope->IsFunctionParamScope()) {
            return scope->AsFunctionParamScope()->GetFunctionScope();
        }
        if (scope->IsFunctionScope() || scope->IsClassScope() || scope->IsGlobalScope() || scope->IsModuleScope()) {
            return scope;
        }
    }
    return nullptr;
}

static void RecordCapturedWrite(Scope const *scope, ir::Identifier const *identifier)
{
    auto *variable = identifier->Variable();
    if (variable == nullptr || !ir::IsBindingWrite(identifier) || !variable->HasFlag(VariableFlags::LOCAL) ||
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

    if (ident->IsReference() && res.variable->Declaration()->IsLetOrConstDecl() &&
        !res.variable->HasFlag(VariableFlags::INITIALIZED) &&
        !res.variable->HasFlag(VariableFlags::INIT_IN_STATIC_BLOCK)) {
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
    auto boundCtx = BoundContext(recordTable_, decl);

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

void Binder::BuildMethodDefinition(ir::MethodDefinition *methodDef)
{
    if (methodDef->BaseOverloadMethod() != nullptr &&
        ir::TopStatement(methodDef)->AsModule()->Program() != Program() &&
        ir::TopStatement(methodDef->BaseOverloadMethod()) != ir::TopStatement(methodDef)) {
        return;
    }
    ES2PANDA_ASSERT(methodDef->Function() != nullptr);
    if (methodDef->Function()->TypeParams() != nullptr) {
        auto scopeCtx = LexicalScope<LocalScope>::Enter(this, methodDef->Function()->TypeParams()->Scope());
        ResolveReferences(methodDef->Function()->TypeParams());
    }
    ResolveMethodDefinition(methodDef);
}

void Binder::BuildAnnotationDeclaration(ir::AnnotationDeclaration *annoDecl)
{
    auto boundCtx = BoundContext(recordTable_, annoDecl);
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

    auto params = func->Scope()->ParamScope()->Params();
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
    auto boundCtx = BoundContext(recordTable_, classDef);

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
        // The implicit base belongs to std.core, even inside a namespace that declares its own Enum.
        ResolveReferenceForScope(classDef->Super(), Program()->GlobalScope());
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

            if ((fieldVar->Declaration()->IsConstDecl() || fieldVar->Declaration()->IsReadonlyDecl()) &&
                prop->Value() == nullptr) {
                fieldVar->AddFlag(VariableFlags::EXPLICIT_INIT_REQUIRED);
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

void Binder::InsertForeignBinding(const util::StringView &name, Variable *var)
{
    TopScope()->InsertForeignBinding(name, var);
}

void Binder::InsertOrAssignForeignBinding(const util::StringView &name, Variable *var)
{
    TopScope()->InsertOrAssignForeignBinding(name, var);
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
        ThrowError(pos, diagnostic::REDEFINITION, {type, localName});
    } else {
        ThrowError(pos, diagnostic::REDEFINITION_DIFF_TYPE, {type, localName});
    }
}

static void AddOverloadFlag(ArenaAllocator *allocator, bool isStdLib, varbinder::Variable *importedVar,
                            varbinder::Variable *variable)
{
    auto *const currentNode = variable->Declaration()->Node()->AsMethodDefinition();
    auto *const method = importedVar->Declaration()->Node()->AsMethodDefinition();

    // Necessary because stdlib and escompat handled as same package, it can be removed after fixing package handling
    auto const getPackageName = [](Variable *var) {
        return ir::TopStatement(var->GetScope()->Node())->AsModule()->Program()->ModuleName();
    };
    if (isStdLib && (getPackageName(importedVar) != getPackageName(variable))) {
        return;
    }

    ES2PANDA_ASSERT(method->Function() != nullptr);
    if (!method->Overloads().empty() && !method->HasOverload(currentNode)) {
        method->AddOverload(currentNode);
        ES2PANDA_ASSERT(currentNode->Function() != nullptr);
        currentNode->Function()->Id()->SetVariable(importedVar);
        currentNode->Function()->AddFlag(ir::ScriptFunctionFlags::OVERLOAD);
        currentNode->Function()->AddFlag(ir::ScriptFunctionFlags::EXTERNAL_OVERLOAD);
        util::UString newInternalName(currentNode->Function()->Scope()->Name(), allocator);
        currentNode->Function()->Scope()->BindInternalName(newInternalName.View());
        return;
    }

    if (!currentNode->HasOverload(method)) {
        currentNode->AddOverload(method);
        if (method->Function()->Scope()->InternalName() == "") {
            method->Function()->Id()->SetVariable(variable);
            method->Function()->AddFlag(ir::ScriptFunctionFlags::OVERLOAD);
            method->Function()->AddFlag(ir::ScriptFunctionFlags::EXTERNAL_OVERLOAD);
            util::UString newInternalName(method->Function()->Scope()->Name(), allocator);
            method->Function()->Scope()->BindInternalName(newInternalName.View());
        }
    }
}

void Binder::ImportAllForeignBindings(const parser::Program *const importedProgram)
{
    const auto *const importGlobalScope = importedProgram->GlobalScope();

    bool const isStdLib = util::Helpers::IsStdLib(Program());

    for (const auto [bindingName, var] : importGlobalScope->Bindings()) {
        if (util::Helpers::IsGlobalVar(var)) {
            continue;
        }
        if (!importGlobalScope->IsForeignBinding(bindingName) && !ir::IsDefaultExported(var->Declaration()->Node()) &&
            (ir::IsExported(var->AsLocalVariable()->Declaration()->Node()))) {
            auto variable = Program()->GlobalClassScope()->FindLocal(bindingName, ResolveBindingOptions::ALL);
            if (variable == nullptr || var == variable) {
                InsertForeignBinding(bindingName, var);
                continue;
            }

            if (variable->Declaration()->IsFunctionDecl() && var->Declaration()->IsFunctionDecl()) {
                AddOverloadFlag(Allocator(), isStdLib, var, variable);
                continue;
            }

            // It will be a redeclaration error, but the imported element has not been placed among the bindings yet
            if (TopScope()->FindLocal(bindingName, ResolveBindingOptions::ALL) == nullptr) {
                InsertForeignBinding(bindingName, var);
            }

            // redeclaration for builtin type,
            // need to erase the redeclaration one and make sure the builtin types initialized successfully.
            if (var->HasFlag(varbinder::VariableFlags::BUILTIN_TYPE)) {
                TopScope()->CorrectForeignBinding(bindingName, var, variable);
            }

            ThrowRedeclarationError(variable->Declaration()->Node()->Start(), var, variable, bindingName);
        }
    }

    for (const auto [bindingName, var] : importedProgram->GlobalClassScope()->StaticMethodScope()->Bindings()) {
        if (!ir::IsDefaultExported(var->Declaration()->Node())) {
            InsertForeignBinding(bindingName, var);
        }
    }

    for (const auto [bindingName, var] : importedProgram->GlobalClassScope()->StaticFieldScope()->Bindings()) {
        if (!ir::IsDefaultExported(var->Declaration()->Node())) {
            InsertForeignBinding(bindingName, var);
        }
    }
}

void Binder::AddImportNamespaceSpecifiersToTopBindings(parser::Program *const importedProgram,
                                                       ir::ImportNamespaceSpecifier *const namespaceSpecifier,
                                                       const ir::ResolvedImportDeclaration *const import)
{
    if (namespaceSpecifier->Local()->Name().Empty()) {
        ImportAllForeignBindings(importedProgram);
    }

    const auto &reexportImports = ReExportImports()[GetExternalProgram(import)];
    for (auto *reexp : reexportImports) {
        for (auto it : reexp->GetResolvedImportDeclarations()->Specifiers()) {
            if (it->IsImportNamespaceSpecifier() && !namespaceSpecifier->Local()->Name().Empty()) {
                continue;
            }

            AddSpecifiersToTopBindings(it, reexp->GetResolvedImportDeclarations());
        }
    }
}

Variable *Binder::FindImportSpecifiersVariable(const util::StringView &imported, parser::Program *const importedProgram)
{
    const auto &globalBindings = importedProgram->GlobalScope()->Bindings();
    auto foundVar = globalBindings.find(imported);
    if (foundVar == globalBindings.end()) {
        const auto &staticMethodBindings = importedProgram->GlobalClassScope()->StaticMethodScope()->Bindings();
        foundVar = staticMethodBindings.find(imported);
        if (foundVar != staticMethodBindings.end()) {
            return foundVar->second;
        }
        const auto &staticDeclBindings = importedProgram->GlobalClassScope()->StaticDeclScope()->Bindings();
        foundVar = staticDeclBindings.find(imported);
        if (foundVar != staticDeclBindings.end()) {
            return foundVar->second;
        }
        bool found = false;
        importedProgram->MaybeIteratePackage([&found, &foundVar, imported](auto *packageFractionOrSelf) {
            if (found) {
                return;
            }
            const auto &staticFieldBindings = packageFractionOrSelf->GlobalClassScope()->StaticFieldScope()->Bindings();
            foundVar = staticFieldBindings.find(imported);
            if (found = foundVar != staticFieldBindings.end(); found) {
                foundVar->second->AsLocalVariable()->AddFlag(VariableFlags::INITIALIZED);
            }
        });

        if (!found) {
            return nullptr;
        }
    }

    return foundVar->second;
}

static bool IsExportedVariable(varbinder::Variable *const var)
{
    return var != nullptr &&
           (ir::IsExported(var->Declaration()->Node()) || ir::IsDefaultExported(var->Declaration()->Node()) ||
            ir::HasExportAlias(var->Declaration()->Node()));
}

std::pair<ir::ResolvedImportDeclaration *, ir::AstNode *> Binder::FindImportDeclInExports(
    const ir::ResolvedImportDeclaration *const import, const util::StringView &imported)
{
    ir::ResolvedImportDeclaration *implDecl = nullptr;
    ir::AstNode *specifier = nullptr;
    std::tie(implDecl, specifier) = FindImportDeclInReExports(import, imported);
    if (implDecl != nullptr) {
        return std::make_pair(implDecl, specifier);
    }
    std::tie(implDecl, specifier) = FindImportDeclInNamedExports(import, imported);
    return std::make_pair(implDecl, specifier);
}

static std::pair<ir::ResolvedImportDeclaration *, ir::AstNode *> FindImportDeclInProgram(
    parser::Program *program, const util::StringView &imported)
{
    for (auto stmt : program->Ast()->AsModule()->Statements()) {
        if (!stmt->IsResolvedImportDeclaration()) {
            continue;
        }
        for (auto specifier : stmt->AsResolvedImportDeclaration()->Specifiers()) {
            if (specifier->IsImportSpecifier() && specifier->AsImportSpecifier()->Local()->Name() == imported) {
                return std::make_pair(stmt->AsResolvedImportDeclaration(), specifier);
            }
            if (specifier->IsImportDefaultSpecifier() &&
                specifier->AsImportDefaultSpecifier()->Local()->Name() == imported) {
                return std::make_pair(stmt->AsResolvedImportDeclaration(), specifier);
            }
        }
    }
    return std::make_pair(nullptr, nullptr);
}

std::pair<ir::ResolvedImportDeclaration *, ir::AstNode *> Binder::FindImportDeclInNamedExports(
    const ir::ResolvedImportDeclaration *const import, [[maybe_unused]] const util::StringView &imported)
{
    auto sourcePath = import->ImportInfo().HasSpecifiedDeclPath() ? import->DeclPath() : import->ResolvedSource();
    auto importMapIter = selectiveExportAliasMultimap_->find(sourcePath);
    if (importMapIter == selectiveExportAliasMultimap_->end()) {
        return std::make_pair(nullptr, nullptr);
    }
    auto pairIter = importMapIter->second.find(imported);
    if (pairIter == importMapIter->second.end()) {
        return std::make_pair(nullptr, nullptr);
    }
    auto [localName, declNode] = pairIter->second;
    auto *currProgram = GetExternalProgram(import);
    if (currProgram == nullptr) {
        return std::make_pair(nullptr, nullptr);
    }
    auto [newImportDecl, specfier] = FindImportDeclInProgram(currProgram, localName);
    if (newImportDecl == nullptr) {
        return std::make_pair(nullptr, nullptr);
    }
    return std::make_pair(newImportDecl->AsResolvedImportDeclaration(), specfier);
}

static ir::AstNode *GetSpecifier(const util::StringView &importedLocal, ir::ResolvedImportDeclaration *decl)
{
    for (auto localSpecfier : decl->Specifiers()) {
        util::StringView name;
        if (localSpecfier->IsImportSpecifier()) {
            name = localSpecfier->AsImportSpecifier()->Local()->Name();
        } else if (localSpecfier->IsImportNamespaceSpecifier()) {
            name = localSpecfier->AsImportNamespaceSpecifier()->Local()->Name();
        } else {
            name = localSpecfier->AsImportDefaultSpecifier()->Local()->Name();
        }
        if (name == importedLocal) {
            return localSpecfier;
        }
    }
    if (decl->Specifiers().size() == 1 && decl->Specifiers()[0]->IsImportNamespaceSpecifier()) {
        return decl->Specifiers()[0];
    }
    ES2PANDA_UNREACHABLE();
}

std::pair<ir::ResolvedImportDeclaration *, ir::AstNode *> Binder::FindImportDeclInReExports(
    const ir::ResolvedImportDeclaration *const import, const util::StringView &imported)
{
    ir::ResolvedImportDeclaration *implDecl = nullptr;
    ir::AstNode *specifier = nullptr;

    const auto &reexportImports = ReExportImports()[GetExternalProgram(import)];
    for (auto *item : reexportImports) {
        auto specifiers = item->GetResolvedImportDeclarations()->Specifiers();
        if (specifiers.empty()) {
            continue;
        }
        if (specifiers[0]->IsImportSpecifier()) {
            if (!std::any_of(specifiers.begin(), specifiers.end(), [&imported](auto it) {
                    return it->AsImportSpecifier()->Local()->Name().Is(imported.Mutf8());
                })) {
                continue;
            }
            implDecl = item->GetResolvedImportDeclarations();
            specifier = GetSpecifier(imported, implDecl);
        } else {
            auto *importedProgram = GetExternalProgram(item->GetResolvedImportDeclarations());
            if (importedProgram == nullptr) {
                continue;
            }
            auto *const var = FindImportSpecifiersVariable(imported, importedProgram);
            if (IsExportedVariable(var)) {
                implDecl = item->GetResolvedImportDeclarations();
                specifier = GetSpecifier(imported, implDecl);
                return std::make_pair(implDecl, specifier);
            }
            auto reExportImport = item->GetResolvedImportDeclarations();
            auto [implDeclOrNullptr, localSpecifier] = FindImportDeclInExports(reExportImport, imported);
            if (implDeclOrNullptr != nullptr) {
                implDecl = implDeclOrNullptr;
                specifier = GetSpecifier(imported, implDecl);
            }
        }
    }
    return std::make_pair(implDecl, specifier);
}

void Binder::ValidateImportVariable(const ir::AstNode *node, const ir::AstNode *declNode,
                                    const util::StringView &imported, const ir::ResolvedImportDeclaration *const import)
{
    if (ir::IsDefaultExported(node) && !ir::IsExported(declNode) &&
        imported != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
        ThrowError(import->Start(), diagnostic::DEFAULT_EXPORT_DIRECT_IMPORTED);
    } else if (!ir::IsExported(node) && !ir::IsDefaultExported(node) && !ir::HasExportAlias(node) &&
               !node->IsImportSpecifier() && !node->IsResolvedImportDeclaration()) {
        ThrowError(import->Start(), diagnostic::IMPORTED_NOT_EXPORTED, {imported});
    }
}

bool Binder::DetectNameConflict(const util::StringView localName, Variable *const var, Variable *const otherVar,
                                ir::Identifier const *local)
{
    if (otherVar == nullptr || var == otherVar) {
        return false;
    }

    if (var->Declaration()->IsFunctionDecl() && otherVar->Declaration()->IsFunctionDecl()) {
        ThrowError(local->Start(), diagnostic::OVERLOADED_FUNCS_MUST_BE_IN_SAME_SCOPE);
        return true;
    }

    bool isAmbient = var->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::DECLARE) && !otherVar->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::DECLARE);
    if (isAmbient) {
        return false;
    }

    ThrowRedeclarationError(local->Start(), var, otherVar, localName);
    return true;
}

Variable *Binder::AddImportSpecifierFromReExport(ir::AstNode *importSpecifier,
                                                 const ir::ResolvedImportDeclaration *const import,
                                                 const util::StringView &imported)
{
    auto [implDecl, localSpecifier] = FindImportDeclInExports(import, imported);
    Variable *localVar = nullptr;
    auto insertBinding = [this, importSpecifier](Variable *var) {
        if (importSpecifier->IsImportSpecifier()) {
            this->InsertOrAssignForeignBinding(importSpecifier->AsImportSpecifier()->Local()->Name(), var);
            importSpecifier->AsImportSpecifier()->Local()->SetVariable(var);
            importSpecifier->AsImportSpecifier()->Imported()->SetVariable(var);
        } else if (importSpecifier->IsImportDefaultSpecifier()) {
            this->InsertOrAssignForeignBinding(importSpecifier->AsImportDefaultSpecifier()->Local()->Name(), var);
            importSpecifier->AsImportDefaultSpecifier()->Local()->SetVariable(var);
        }
    };
    if (implDecl != nullptr) {
        if (localSpecifier->IsImportSpecifier() || localSpecifier->IsImportDefaultSpecifier()) {
            std::optional<GlobalScopeContext> scopeCtx;
            ir::AstNode *global = localSpecifier;
            while (global != nullptr && !global->IsModule()) {
                global = global->Parent();
            }
            if (global != nullptr) {
                scopeCtx.emplace(this, global->AsModule()->Program(), global->Scope()->AsGlobalScope());
            }
            AddSpecifiersToTopBindings(localSpecifier, implDecl);
            if (localSpecifier->IsImportSpecifier()) {
                localVar = localSpecifier->AsImportSpecifier()->Imported()->Variable();
                insertBinding(localVar);
            } else if (localSpecifier->IsImportDefaultSpecifier()) {
                localVar = localSpecifier->AsImportDefaultSpecifier()->Local()->Variable();
                insertBinding(localVar);
            }
        } else {
            AddSpecifiersToTopBindings(importSpecifier, implDecl);
        }

        return localVar;
    }

    ThrowError(importSpecifier->Start(), diagnostic::IMPORT_NOT_FOUND, {imported});
    return nullptr;
}

util::StringView Binder::GetAdjustedImportedName(ir::ImportSpecifier *const importSpecifier,
                                                 const ir::ResolvedImportDeclaration *const import)
{
    auto imported = importSpecifier->Imported()->Name();
    for (auto const item : import->Specifiers()) {
        if (item->IsImportSpecifier() && item->AsImportSpecifier()->Local()->Name().Is(imported.Mutf8()) &&
            !item->AsImportSpecifier()->Local()->Name().Is(item->AsImportSpecifier()->Imported()->Name().Mutf8())) {
            imported = item->AsImportSpecifier()->Imported()->Name();
        }
    }

    return imported;
}

// CC-OFFNXT(huge_method, G.FUN.01-CPP) solid logic
bool Binder::AddImportSpecifiersToTopBindings(parser::Program *const importedProgram,
                                              ir::ImportSpecifier *const importSpecifier,
                                              const ir::ResolvedImportDeclaration *const import)
{
    if (!importSpecifier->Imported()->IsIdentifier()) {
        return true;
    }

    auto imported = GetAdjustedImportedName(importSpecifier, import);

    auto sourcePath = import->ImportInfo().HasSpecifiedDeclPath() ? import->DeclPath() : import->ResolvedSource();
    auto [nameToSearchFor, exportNode] = FindNameAndNodeInAliasMap(sourcePath, imported);
    if (nameToSearchFor.Empty()) {
        nameToSearchFor = imported;
    }

    auto *var = FindImportSpecifiersVariable(nameToSearchFor, importedProgram);

    bool varFoundThroughReExport = false;
    if (var == nullptr) {
        var = AddImportSpecifierFromReExport(importSpecifier, import, imported);
        varFoundThroughReExport = var != nullptr;
    }
    if (var == nullptr) {
        return false;
    }

    importSpecifier->Imported()->SetVariable(var);
    ir::Identifier *const local = importSpecifier->Local();
    local->SetVariable(var);

    auto [implDecl, localSpecifier] = FindImportDeclInReExports(import, imported);
    if (localSpecifier != nullptr) {
        exportNode = localSpecifier;
    }

    ValidateImportVariable(exportNode != nullptr ? exportNode : var->Declaration()->Node(), var->Declaration()->Node(),
                           imported, import);

    const auto &localName = local->Name();
    auto varInGlobalClassScope = Program()->GlobalClassScope()->FindLocal(localName, ResolveBindingOptions::ALL);
    auto previouslyImportedVariable = TopScope()->FindLocal(localName, ResolveBindingOptions::ALL);
    if (DetectNameConflict(localName, var, varInGlobalClassScope, local) ||
        DetectNameConflict(localName, var, previouslyImportedVariable, local)) {
        return true;
    }

    if (var->Declaration()->Node()->IsAnnotationDeclaration() &&
        var->Declaration()->Node()->AsAnnotationDeclaration()->GetBaseName()->Name() != localName) {
        ThrowError(import->Start(), diagnostic::IMPORT_RENAMES_ANNOTATION, {var->Declaration()->Name()});
        return false;
    }

    // The first part of the condition will be true, if something was given an alias when exported, but we try
    // to import it using its original name and if original name is not exported.
    if ((exportNode == nullptr && !varFoundThroughReExport) && ir::HasExportAlias(var->Declaration()->Node()) &&
        !ir::IsExported(var->Declaration()->Node())) {
        ThrowError(importSpecifier->Start(), diagnostic::IMPORT_NOT_FOUND, {imported});
        return false;
    }
    InsertOrAssignForeignBinding(localName, var);
    return true;
}

using GlobalBindingItem = std::pair<const util::StringView, std::pair<util::StringView, ir::AstNode const *>>;
static bool IsDefaultExported(const GlobalBindingItem &item)
{
    if (item.second.second == nullptr) {
        return false;
    }
    if (ir::IsDefaultExported(item.second.second)) {
        return true;
    }
    if (!item.second.second->IsResolvedImportDeclaration()) {
        return false;
    }

    auto *specifier = item.second.second->AsResolvedImportDeclaration()->Specifiers()[0];
    util::StringView name;
    if (specifier->IsImportSpecifier()) {
        name = specifier->AsImportSpecifier()->Local()->Name();
    } else if (specifier->IsImportNamespaceSpecifier()) {
        name = specifier->AsImportNamespaceSpecifier()->Local()->Name();
    } else {
        ES2PANDA_UNREACHABLE();
    }
    return name == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY;
}

void Binder::AddImportDefaultSpecifiersToTopBindings(parser::Program *const importedProgram,
                                                     ir::ImportDefaultSpecifier *const importDefaultSpecifier,
                                                     const ir::ResolvedImportDeclaration *const import)
{
    // NOTE(dkofanov): #32418. Enforce assert 'importedProgram->Binder() == this'.
    ES2PANDA_ASSERT(&importedProgram->Binder()->GetSelectiveExportAliasMultimap() ==
                    &GetSelectiveExportAliasMultimap());
    const auto &selectMap = GetSelectiveExportAliasMultimap();

    ir::Identifier *const local = importDefaultSpecifier->Local();
    const auto &localName = local->Name();

    auto selectMap2 = selectMap.find(import->ResolvedSource());
    if (selectMap2 != selectMap.end()) {
        auto item1 = std::find_if(selectMap2->second.begin(), selectMap2->second.end(), IsDefaultExported);
        if (item1 != selectMap2->second.end()) {
            auto var = FindImportSpecifiersVariable(item1->first, importedProgram);
            if (var == nullptr) {
                var = AddImportSpecifierFromReExport(importDefaultSpecifier, import, item1->first);
            }
            if (var == nullptr) {
                return;
            }
            local->SetVariable(var);
            InsertOrAssignForeignBinding(localName, var);
            return;
        }
    }

    if (auto var = FindImportSpecifiersVariable(compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY, importedProgram);
        var != nullptr) {
        local->SetVariable(var);
        InsertForeignBinding(localName, var);
        return;
    }

    if (auto var = FindStaticBinding(importedProgram, import); var != nullptr) {
        local->SetVariable(var);
        var->AsLocalVariable()->AddFlag(VariableFlags::INITIALIZED);
        auto varInGlobalClassScope = Program()->GlobalClassScope()->FindLocal(localName, ResolveBindingOptions::ALL);
        auto previouslyImportedVariable = TopScope()->FindLocal(localName, ResolveBindingOptions::ALL);
        if (DetectNameConflict(localName, var, varInGlobalClassScope, local) ||
            DetectNameConflict(localName, var, previouslyImportedVariable, local)) {
            return;
        }
        InsertForeignBinding(localName, var);
        return;
    }
}

static Variable *FindInStatic(parser::Program *program)
{
    auto predicateFunc = [](const auto &item) { return ir::IsDefaultExported(item.second->Declaration()->Node()); };
    const auto &staticMethodBindings = program->GlobalClassScope()->StaticMethodScope()->Bindings();
    auto result = std::find_if(staticMethodBindings.begin(), staticMethodBindings.end(), predicateFunc);
    if (result == staticMethodBindings.end()) {
        const auto &staticFieldBindings = program->GlobalClassScope()->StaticFieldScope()->Bindings();
        result = std::find_if(staticFieldBindings.begin(), staticFieldBindings.end(), predicateFunc);
        if (result == staticFieldBindings.end()) {
            const auto &staticDeclBindings = program->GlobalClassScope()->StaticDeclScope()->Bindings();
            result = std::find_if(staticDeclBindings.begin(), staticDeclBindings.end(), predicateFunc);
            if (result == staticDeclBindings.end()) {
                return nullptr;
            }
        }
    }
    return result->second;
}

static Variable *FindInInstance(parser::Program *program)
{
    auto predicateFunc = [](const auto &item) {
        return ir::IsDefaultExported(item.second->Declaration()->Node());
    };
    const auto &instanceMethodBindings = program->GlobalClassScope()->InstanceMethodScope()->Bindings();
    auto result = std::find_if(instanceMethodBindings.begin(), instanceMethodBindings.end(), predicateFunc);
    if (result == instanceMethodBindings.end()) {
        const auto &instanceFieldBindings = program->GlobalClassScope()->InstanceFieldScope()->Bindings();
        result = std::find_if(instanceFieldBindings.begin(), instanceFieldBindings.end(), predicateFunc);
        if (result == instanceFieldBindings.end()) {
            const auto &instanceDeclBindings = program->GlobalClassScope()->InstanceDeclScope()->Bindings();
            result = std::find_if(instanceDeclBindings.begin(), instanceDeclBindings.end(), predicateFunc);
            if (result == instanceDeclBindings.end()) {
                return nullptr;
            }
        }
    }
    return result->second;
}

varbinder::Variable *Binder::FindStaticBinding(parser::Program *const importedProgram,
                                               const ir::ResolvedImportDeclaration *const import)
{
    auto result = FindInInstance(importedProgram);
    if (result != nullptr) {
        return result;
    }
    result = FindInStatic(importedProgram);
    if (result != nullptr) {
        return result;
    }

    ThrowError(import->Start(), diagnostic::DEFAULT_IMPORT_NOT_FOUND);
    return nullptr;
}

parser::Program *Binder::GetExternalProgram(const ir::ResolvedImportDeclaration *import)
{
    auto importee = GetContext()->parser->GetImportPathManager()->SearchResolved(import->ImportInfo());
    if (importee == nullptr) {
        if (ark::os::file::File::IsDirectory(std::string(import->ResolvedSource()))) {
            ThrowError(import->Start(), diagnostic::MODULE_INDEX_MISSING, {import->ResolvedSource()});
        } else {
            ThrowError(import->Start(), diagnostic::IMPORT_NOT_FOUND_2, {import->ResolvedSource()});
        }
    }
    return importee;
}

void Binder::AddSpecifiersToTopBindings(ir::AstNode *const specifier, const ir::ResolvedImportDeclaration *const import)
{
    auto *importedProgram = GetExternalProgram(import);
    if (importedProgram == nullptr || importedProgram->Ast() == nullptr || importedProgram->Ast()->Scope() == nullptr) {
        return;
    }

    if (specifier->IsImportNamespaceSpecifier()) {
        AddImportNamespaceSpecifiersToTopBindings(importedProgram, specifier->AsImportNamespaceSpecifier(), import);
    } else if (specifier->IsImportSpecifier()) {
        AddImportSpecifiersToTopBindings(importedProgram, specifier->AsImportSpecifier(), import);
    } else if (specifier->IsImportDefaultSpecifier()) {
        AddImportDefaultSpecifiersToTopBindings(importedProgram, specifier->AsImportDefaultSpecifier(), import);
    }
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
        case ir::AstNodeType::EXPORT_NAMED_DECLARATION: {
            break;
        }
        case ir::AstNodeType::RESOLVED_IMPORT_DECLARATION: {
            return BuildImportDeclaration(childNode->AsResolvedImportDeclaration());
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

bool Binder::BuildInternalName(ir::ScriptFunction *scriptFunc)
{
    const bool isExternal = recordTable_->IsExternal();
    if (isExternal) {
        scriptFunc->AddFlag(ir::ScriptFunctionFlags::EXTERNAL);
    }

    if (scriptFunc->IsArrow()) {
        return true;
    }

    auto *funcScope = scriptFunc->Scope();
    funcScope->BindName(recordTable_->RecordName());

    return scriptFunc->Body() != nullptr && !isExternal;
}

bool Binder::BuildInternalNameWithCustomRecordTable(ir::ScriptFunction *const scriptFunc,
                                                    RecordTable *const recordTable)
{
    const bool isExternal = recordTable->IsExternal();
    if (isExternal) {
        scriptFunc->AddFlag(ir::ScriptFunctionFlags::EXTERNAL);
    }

    if (scriptFunc->IsArrow()) {
        return true;
    }

    auto *const funcScope = scriptFunc->Scope();
    funcScope->BindName(recordTable->RecordName());

    return scriptFunc->Body() != nullptr && !isExternal;
}

void Binder::AddCompilableFunction(ir::ScriptFunction *func)
{
    /*
     * NOTE(knazarov) Here it is important to leave IsAsyncFunc, since
     * for stackless we need to omit compilation of these 'native' funcs
     */
    if (!GetContext()->config->options->IsStacklessCoros() && func->IsAsyncFunc()) {
        return;
    }

    if (func->IsArrow()) {
        return;
    }

    AddCompilableFunctionScope(func->Scope());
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
    ss << (func->IsExternalOverload() ? funcScope->InternalName() : funcScope->Name())
       << compiler::Signatures::METHOD_SEPARATOR;

    const auto *signature = func->Signature();
    const auto funcName = util::Helpers::FunctionName(Allocator(), func);

    if (func->IsStaticBlock()) {
        ss << compiler::Signatures::CCTOR;
    } else if (func->IsConstructor() && funcName.Is(compiler::Signatures::CONSTRUCTOR_NAME)) {
        ss << compiler::Signatures::CTOR;
    } else {
        std::string newName;
        if (func->IsGetter()) {
            newName = util::NameMangler::CreateMangledNameByTypeAndName(
                util::NameMangler::GET, util::Helpers::FunctionName(Allocator(), func));
            ss << newName;
        } else if (func->IsSetter()) {
            newName = util::NameMangler::CreateMangledNameByTypeAndName(
                util::NameMangler::SET, util::Helpers::FunctionName(Allocator(), func));
            ss << newName;
        } else {
            ss << funcName;
        }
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

inline constexpr std::string_view STD_PREFIX = "std.";

static void BindImports(Binder *binder)
{
    for (auto *stmt : binder->Program()->Ast()->Statements()) {
        if (stmt->IsResolvedImportDeclaration()) {
            binder->BuildImportDeclaration(stmt->AsResolvedImportDeclaration());
        }
    }
}

static void TraverseAST(Binder *binder)
{
    auto &stmts = binder->Program()->Ast()->StatementsForUpdates();
    if (binder->Program()->GetImportInfo().ModuleName() == compiler::Signatures::SIMULT_MODULE_NAME) {
        stmts.clear();
        return;
    }

    const auto moduleClass = std::find_if(stmts.begin(), stmts.end(), [](const ir::Statement *stmt) {
        return stmt->IsClassDeclaration() && stmt->AsClassDeclaration()->Definition()->IsGlobal();
    });
    if (moduleClass != stmts.end()) {
        const auto begin = std::find_if(stmts.rbegin(), stmts.rend(), [](const ir::Statement *stmt) {
                               return stmt->IsResolvedImportDeclaration();
                           }).base();

        const auto index = std::distance(begin, moduleClass);
        std::rotate(begin, begin + index, begin + index + 1);
    }

    for (auto *stmt : stmts) {
        if (!stmt->IsResolvedImportDeclaration()) {
            binder->ResolveReference(stmt);
        }
    }
}

// A module and a type in another module can claim the same descriptor.
// Check all bound names before the emitter merges external dependencies.
static void CheckModuleNames(Binder *binder)
{
    std::unordered_set<std::string_view> modules {binder->Program()->ModuleName()};
    for (const auto &[name, files] : binder->GetContext()->config->options->ArkTSConfig().Modules()) {
        modules.insert(name);
    }
    for (const auto &[program, table] : binder->GetExternalRecordTable()) {
        modules.insert(program->ModuleName());
    }
    const auto check = [&](util::StringView name, const ir::Identifier *id) {
        if (modules.count(name.Utf8()) != 0) {
            binder->ThrowError(id->Start(), diagnostic::ID_REDECLARED, {name});
        }
    };
    const auto checkTable = [&](const RecordTable *table) {
        for (auto *cls : table->ClassDefinitions()) {
            if (!cls->IsGlobal()) {
                check(cls->InternalName(), cls->Ident());
            }
        }
        for (auto *iface : table->InterfaceDeclarations()) {
            check(iface->InternalName(), iface->Id());
        }
        for (auto *annotation : table->AnnotationDeclarations()) {
            check(annotation->InternalName(), annotation->GetBaseName());
        }
    };
    checkTable(binder->GetGlobalRecordTable());
    for (const auto &[program, table] : binder->GetExternalRecordTable()) {
        checkTable(table);
    }
}

void Binder::BuildProgram()
{
    // NOTE(dkofanov): remove from varbinder state:
    Program()->SetRecordTable(globalRecordTable_);
    const auto bindImports = [this](parser::Program *program) {
        if (program->IsASTLowered() || !program->IsProgramModified()) {
            return;
        }
        GlobalScopeContext scope(this, program, program->GlobalScope());
        for (auto *defaultImport : defaultImports_) {
            BuildImportDeclaration(defaultImport);
        }
        BindImports(this);
    };
    const auto buildExternal = [this, &bindImports](parser::Program *program) {
        // Package fractions share a global scope. Their merged declarations can use imports from any fraction.
        program->MaybeIteratePackage(bindImports);
        program->MaybeIteratePackage([this](auto *fraction) { BuildExternalProgram(fraction); });
    };
    // A tmp solution caused by #23877, needs to check stdlib first to avoid a bug in std/math/math.ets
    // After the bug fixed, we can merge these 2 loop.
    Program()->GetExternalDecls()->Visit<false>([&buildExternal](auto *extProg) {
        if (extProg->ModuleName().substr(0, STD_PREFIX.length()) == STD_PREFIX) {
            buildExternal(extProg);
        }
    });
    Program()->GetExternalDecls()->Visit<false>([&buildExternal](auto *extProg) {
        if (extProg->ModuleName().substr(0, STD_PREFIX.length()) != STD_PREFIX) {
            buildExternal(extProg);
        }
    });

    bindImports(Program());
    TraverseAST(this);
    CheckModuleNames(this);

    // NOTE(dkofanov): For some reason, reexports from all the programs are stored in a single container.
    ValidateReexports();
}

void Binder::BuildExternalProgram(parser::Program *extProgram)
{
    auto *savedProgram = Program();
    auto *savedRecordTable = recordTable_;
    auto *savedTopScope = TopScope();

    auto flags = Program()->Binder()->IsGenStdLib() || (extProgram->IsBuiltSimultaneously())
                     ? RecordTableFlags::NONE
                     : RecordTableFlags::EXTERNAL;
    auto *extRecordTable = Allocator()->New<RecordTable>(Allocator(), extProgram, flags);
    extRecordTable->SetClassDefinition(extProgram->GlobalClass());

    // NOTE(dkofanov): 'externalRecordTable_' should be eliminated, recordTables should be stored in programs
    // themselves.
    externalRecordTable_.insert({extProgram, extRecordTable});

    ResetTopScope(extProgram->GlobalScope());
    recordTable_ = extRecordTable;
    extProgram->SetRecordTable(extRecordTable);
    SetProgram(extProgram);

    if (extProgram->IsASTLowered() || !extProgram->IsProgramModified()) {
        extRecordTable->Merge(extProgram->Binder()->GetExternalRecordTable().at(extProgram));
    } else {
        TraverseAST(this);
    }

    ValidateReexports();

    SetProgram(savedProgram);
    recordTable_ = savedRecordTable;
    ResetTopScope(savedTopScope);
}

bool Binder::CheckRecordTablesConsistency(parser::Program *program /* = nullptr */) const
{
    bool ok {true};
    auto mainProg = GetContext()->parserProgram;
    ok &= (GetExternalRecordTable().find(mainProg) == GetExternalRecordTable().cend());
    ok &= (mainProg->GetRecordTable() == GetGlobalRecordTable());

    if (program == nullptr) {
        mainProg->GetExternalDecls()->Visit([this, &ok](auto *extProgram) {
            ok &= (extProgram->GetRecordTable() == GetExternalRecordTable().find(extProgram)->second);
            ok &= (extProgram->GetRecordTable() != GetGlobalRecordTable());
        });
    } else if (program != mainProg) {
        ok &= (program->GetRecordTable() == GetExternalRecordTable().find(program)->second);
        ok &= (program->GetRecordTable() != GetGlobalRecordTable());
    }
    return ok;
}

void Binder::BuildNewClassInstanceExpression(ir::NewClassInstanceExpression *classInstance)
{
    ResolveReference(classInstance->GetTypeRef());

    for (auto *arg : classInstance->GetArguments()) {
        ResolveReference(arg);
    }
}

void Binder::BuildImportDeclaration(ir::ResolvedImportDeclaration *decl)
{
    if (!decl->IsValid()) {
        return;
    }

    const auto &specifiers = decl->Specifiers();
    for (auto specifier : specifiers) {
        AddSpecifiersToTopBindings(specifier, decl);
    }
}

Variable *Binder::ValidateImportSpecifier(const ir::ImportSpecifier *const specifier,
                                          const ir::ResolvedImportDeclaration *const import)
{
    auto *importedProgram = GetExternalProgram(import);
    if (importedProgram == nullptr) {
        return nullptr;
    }

    auto imported = specifier->Imported()->Name();
    for (const auto *const item : import->Specifiers()) {
        // Handle alias
        // export {foo as FOO}
        if (item->IsImportSpecifier() && item->AsImportSpecifier()->Local()->Name().Is(imported.Mutf8()) &&
            !item->AsImportSpecifier()->Local()->Name().Is(item->AsImportSpecifier()->Imported()->Name().Mutf8())) {
            imported = item->AsImportSpecifier()->Imported()->Name();
        }
        if (auto foundAlias = FindNameInAliasMap(importedProgram->AbsoluteName(), imported); !foundAlias.Is("")) {
            imported = foundAlias;
        }
    }

    auto *var = FindImportSpecifiersVariable(imported, importedProgram);
    if (var != nullptr) {
        return var;
    }

    // Failed to find variable, go through reexports
    auto [implDecl, localSpecifier] = FindImportDeclInExports(import, imported);
    if (implDecl != nullptr) {
        return ValidateImportSpecifier(specifier, implDecl);
    }

    if (var = FindStaticBinding(importedProgram, import); var != nullptr) {
        InsertForeignBinding(specifier->Local()->Name(), var);
        return var;
    }

    return nullptr;
}

void Binder::ValidateReexports()
{
    // This will throw syntax error if the reexport is incorrect
    // This will also set variables and check for ambiguous reexports
    const auto &reexports = ReExportImports()[Program()];
    for (auto *reexport : reexports) {
        ValidateReexportDeclaration(reexport);
    }

    reexportedNames_.clear();
}

void Binder::ThrowReexportError(const parser::Program *importedProgram,
                                const ir::ResolvedImportDeclaration *const import)
{
    const auto *const importGlobalScope = importedProgram->GlobalScope();
    for (const auto &[bindingName, var] : importGlobalScope->Bindings()) {
        if (util::Helpers::IsGlobalVar(var)) {
            continue;
        }
        if (!importGlobalScope->IsForeignBinding(bindingName) && !ir::IsDefaultExported(var->Declaration()->Node()) &&
            ir::IsExported(var->AsLocalVariable()->Declaration()->Node())) {
            if (!reexportedNames_.insert(bindingName).second) {
                ThrowError(import->Start(), diagnostic::ALREADY_EXPORTED, {bindingName});
            }
        }
    }
}

void Binder::ValidateReexportDeclaration(ir::ReExportDeclaration *decl)
{
    // Reexport declarations are available in all files, see ReExportImports()
    // Check that reexport declaration is in this file
    ES2PANDA_ASSERT(Program() == decl->Program());

    const auto *const import = decl->GetResolvedImportDeclarations();
    const auto &specifiers = import->Specifiers();
    for (auto const specifier : specifiers) {
        // Example: export {foo} from "./A"
        if (specifier->IsImportSpecifier()) {
            auto importSpecifier = specifier->AsImportSpecifier();
            auto imported = importSpecifier->Imported();
            auto local = importSpecifier->Local();

            auto *const var = ValidateImportSpecifier(importSpecifier, import);
            if (var == nullptr) {
                ThrowError(import->Start(), diagnostic::EXPORT_INCORRECT, {imported->Name()});
                continue;
            }

            imported->SetVariable(var);
            local->SetVariable(var);

            // Remember reexported name to check for ambiguous reexports
            if (!reexportedNames_.insert(local->Name()).second) {
                ThrowError(import->Start(), diagnostic::AMBIGUOUS_EXPORT, {local->Name()});
                continue;
            }
        }

        if (specifier->IsImportNamespaceSpecifier()) {
            // NOTE: See issue #1122
            auto *importedProgram = GetExternalProgram(import);
            if (importedProgram == nullptr || !specifier->AsImportNamespaceSpecifier()->Local()->Name().Empty()) {
                continue;
            }
            ThrowReexportError(importedProgram, import);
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

namespace ark::es2panda::varbinder {
void Binder::AddReExportImport(ir::ReExportDeclaration *reExport) noexcept
{
        reExportImports_[reExport->Program()].push_back(reExport);
    }
}
