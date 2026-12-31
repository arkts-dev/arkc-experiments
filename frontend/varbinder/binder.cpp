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
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/functionType.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <sstream>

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
    if (ident->IsErrorPlaceHolder()) {
        CreateDummyVariable(this, ident);
        return;
    }

    auto *variable = GetScope()->FindLexical(ident).variable;
    if (variable == nullptr) {
        ThrowUnresolvableType(ident->Start(), name);
        CreateDummyVariable(this, ident);
        return;
    }
    auto *decl = variable->Declaration();
    if (decl->IsIntrinsicTypeDecl() && ident->IsAnnotationName()) {
        ThrowError(ident->Start(), diagnostic::NOT_AN_ANNOTATION, {name});
        CreateDummyVariable(this, ident);
        return;
    }
    if (decl->IsModuleNamespaceDecl() || decl->IsIntrinsicTypeDecl()) {
        ident->SetVariable(variable);
        return;
    }

    switch (decl->Node()->Type()) {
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
        case ir::AstNodeType::ANNOTATION_DECLARATION:
            ident->SetVariable(variable);
            return;
        case ir::AstNodeType::TS_TYPE_PARAMETER:
            CheckAndSetVariableReference(this, ident, variable);
            return;
        default:
            ThrowError(ident->Start(), ident->IsAnnotationName() ? diagnostic::NOT_AN_ANNOTATION
                                                                   : diagnostic::VALUE_NAME_AS_TYPE,
                       {name});
            CreateDummyVariable(this, ident);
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

void Binder::LookupIdentReference(ir::Identifier *ident)
{
    if (ident->IsErrorPlaceHolder() || !ident->IsValueReference()) {
        return;
    }
    if (ident->Variable() != nullptr) {
        RecordCapturedWrite(GetScope(), ident);
        return;
    }

    auto res = GetScope()->FindLexical(ident);
    auto *variable = res.variable;
    if (variable == nullptr) {
        return;
    }

    if (variable->Declaration()->IsIntrinsicTypeDecl()) {
        ThrowError(ident->Start(), diagnostic::TYPE_NAME_AS_VALUE, {ident->Name()});
        CreateDummyVariable(this, ident);
        return;
    }

    if (res.functionDepth > 1 && variable->HasFlag(VariableFlags::LOCAL) && !variable->IsGlobalVariable()) {
        auto *owner = EnclosingCaptureScope(GetScope())->Node();
        if (!owner->IsScriptFunction() || !owner->AsScriptFunction()->IsArrow()) {
            ThrowInvalidCapture(ident->Start(), ident->Name());
        }
    }

    // Module traversal order says nothing about when an imported value is initialized.
    if (variable->Declaration()->IsLetOrConstDecl() && !variable->HasFlag(VariableFlags::INITIALIZED) &&
        !variable->HasFlag(VariableFlags::INIT_IN_STATIC_BLOCK) && variable->GetScope()->DeclaringProgram() == Program()) {
        ThrowTDZ(ident->Start(), ident->Name());
    }

    ident->SetVariable(variable);
    RecordCapturedWrite(GetScope(), ident);
}

void Binder::BuildClassProperty(const ir::ClassProperty *prop)
{
    ResolveReferences(prop);
}

void Binder::BuildTypeReference(ir::TypeReference *typeRef)
{
    auto *baseName = typeRef->BaseName();
    ES2PANDA_ASSERT(baseName->Parent() == typeRef);
    ES2PANDA_ASSERT(baseName->Role() == ir::IdentifierRole::TYPE_NAME || baseName->IsAnnotationName());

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
    for (auto *extend : decl->Extends()) {
        ResolveReference(extend);
    }

    if (decl->HasAnnotations()) {
        for (auto *anno : decl->Annotations()) {
            ResolveReference(anno);
        }
    }

    if (CanDeferMembers(decl->Scope())) {
        return;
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

void Binder::ResolveObjectDeclaration(ir::AstNode *declaration)
{
    if (declaration->Scope() == nullptr) {
        ES2PANDA_ASSERT(CanDeferMembers(GetScope()));
        return;
    }
    auto resolve = [this, declaration]() {
        if (declaration->IsClassDefinition()) {
            ResolveClassDefinition(declaration->AsClassDefinition());
        } else {
            ResolveInterfaceDeclaration(declaration->AsTSInterfaceDeclaration());
        }
    };
    auto *params = declaration->IsClassDefinition() ? declaration->AsClassDefinition()->TypeParams()
                                                     : declaration->AsTSInterfaceDeclaration()->TypeParams();
    if (params == nullptr) {
        return resolve();
    }
    auto scope = LexicalScope<LocalScope>::Enter(this, params->Scope());
    ResolveReferences(params);
    resolve();
}

bool Binder::CanDeferMembers(const Scope *scope) const
{
    // Only the selected ABC supplies producer-checked declarations. Handwritten
    // declaration files and all sources owned by this invocation require binding.
    auto const *program = scope->DeclaringProgram();
    return program != nullptr && program->Is<util::ModuleKind::CACHE_DECL>() &&
           program->GetImportInfo().ReferencesABC() && !GetContext()->IsCompilationInput(program);
}

void Binder::BindNamespace(ir::ClassDefinition *ns)
{
    ES2PANDA_ASSERT(ns->IsNamespaceTransformed());
    if (ns->Scope() != nullptr) {
        return;
    }
    // Enum lowering can request a nested namespace before its parent is open.
    if (ns->Ident()->Variable() == nullptr) {
        BindNamespace(ns->Parent()->Parent()->AsClassDefinition());
    }
    BindImportedType(ns, ns->Ident()->Variable()->GetScope());
}

void Binder::BindImportedType(ir::AstNode *declaration, Scope *owner)
{
    ES2PANDA_ASSERT(declaration->Scope() == nullptr && CanDeferMembers(owner));
    auto *program = owner->DeclaringProgram();
    GlobalScopeContext global(this, program);
    auto lexical = LexicalScope<Scope>::Enter(this, owner);
    compiler::ScopesInitPhase::InitImportedType(declaration, program);
    // Imports and enum lowering need names before the reference pass. That
    // pass registers the namespace and resolves the children already present.
    if (declaration->IsClassDefinition() && declaration->AsClassDefinition()->InternalName().Empty()) {
        ES2PANDA_ASSERT(declaration->AsClassDefinition()->IsNamespaceTransformed());
        return;
    }
    ResolveObjectDeclaration(declaration);
}

void Binder::BindImportedMembers(ir::AstNode *declaration)
{
    auto *scope = declaration->Scope()->AsClassScope();
    ES2PANDA_ASSERT(CanDeferMembers(scope));
    scope->InitMemberScopes(Allocator());
    auto *program = scope->DeclaringProgram();
    GlobalScopeContext global(this, program);
    auto lexical = LexicalScope<ClassScope>::Enter(this, scope);
    compiler::ScopesInitPhase::InitImportedMembers(declaration, program);
}

void Binder::BindField(ir::ClassProperty *field)
{
    auto *variable = field->Id()->Variable();
    if (!variable->HasFlag(VariableFlags::DEFERRED_FIELD)) {
        return;
    }
    variable->RemoveFlag(VariableFlags::DEFERRED_FIELD);
    auto *scope = variable->GetScope()->AsClassScope();
    ES2PANDA_ASSERT(CanDeferMembers(scope));
    auto *program = scope->DeclaringProgram();
    GlobalScopeContext global(this, program);
    auto lexical = LexicalScope<ClassScope>::Enter(this, scope);
    // The field itself is already indexed in its owner's scope.
    field->Iterate([program](auto *child) { compiler::ScopesInitPhase::RunExternalNode(child, program); });
    ResolveReferences(field);
}

void Binder::BindMethod(ir::MethodDefinition *method)
{
    if (auto *base = method->BaseOverloadMethod()) {
        method = base;
    }
    if (method->Function()->Scope() != nullptr) {
        return;
    }
    auto *owner = method->Id()->Variable()->GetScope()->AsClassScope();
    ES2PANDA_ASSERT(CanDeferMembers(owner));
    auto *program = owner->DeclaringProgram();
    GlobalScopeContext global(this, program);
    auto lexical = LexicalScope<ClassScope>::Enter(this, owner);
    GetContext()->parser->ParseModuleSignature(program, method->Function());
    compiler::ScopesInitPhase::RunExternalNode(method->Function(), program);
    for (auto *overload : method->Overloads()) {
        GetContext()->parser->ParseModuleSignature(program, overload->Function());
        compiler::ScopesInitPhase::RunExternalNode(overload->Function(), program);
    }
    BuildMethodDefinition(method);
}

void Binder::InitMethodBodyScope(ir::ScriptFunction *function)
{
    auto *scope = function->Scope();
    auto *program = scope->DeclaringProgram();
    GlobalScopeContext global(this, program);
    auto lexical = LexicalScope<FunctionScope>::Enter(this, scope);
    compiler::ScopesInitPhase::InitMethodBody(function, program);
}

void Binder::BindMethodBody(ir::ScriptFunction *function)
{
    auto *body = function->Body();
    auto *scope = function->Scope();
    if (body->IsBlockStatement() && body->Scope() == nullptr) {
        InitMethodBodyScope(function);
    } else if (!function->IsExternal()) {
        return;
    }
    GlobalScopeContext global(this, scope->DeclaringProgram());
    auto lexical = LexicalScope<FunctionScope>::Enter(this, scope);
    ResolveReference(body);
}

void Binder::BuildMethodDefinition(ir::MethodDefinition *methodDef)
{
    if (auto *base = methodDef->BaseOverloadMethod()) {
        auto *owner = ir::EnclosingModule(methodDef);
        if (owner != Program() && owner != ir::EnclosingModule(base)) {
            return;
        }
    }
    ES2PANDA_ASSERT(methodDef->Function() != nullptr);
    if (methodDef->Function()->Scope() == nullptr && CanDeferMembers(GetScope())) {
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

    const auto &params = func->Scope()->ParamScope()->Params();
    if (!params.empty() && params.front()->Name() == MANDATORY_PARAM_THIS && !func->HasReceiver()) {
        return;  // Implicit this parameter is already inserted by ResolveReferences(), don't insert it twice.
    }

    AddFunctionThisParam(func);
}

void Binder::BuildMemberExpression(ir::MemberExpression *memberExpr)
{
    ResolveReference(memberExpr->Object());

    if (memberExpr->Kind() == ir::MemberExpressionKind::ELEMENT_ACCESS) {
        ResolveReference(memberExpr->Property());
    }
}

LocalScope *Binder::ResolvePropertyReference(ir::ClassProperty *prop, ClassScope *scope)
{
    ResolveReferences(prop);

    if (prop->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        return scope->StaticFieldScope();
    }

    return scope->InstanceFieldScope();
}

void Binder::ResolveClassDefinition(ir::ClassDefinition *classDef)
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
            base->SetVariable(scope->FindLocal(base->Name(), ResolveBindingOptions::ALL));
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

    if (!classDef->IsModule() && CanDeferMembers(GetScope())) {
        return;
    }
    for (auto *stmt : classDef->Body()) {
        if (!stmt->IsClassProperty()) {
            continue;
        }
        auto *const prop = stmt->AsClassProperty();
        if (auto *var = prop->Id()->Variable(); var != nullptr && var->HasFlag(VariableFlags::DEFERRED_FIELD)) {
            continue;
        }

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

LocalVariable *Binder::AddFunctionThisParam(ir::ScriptFunction *func)
{
    auto *scope = func->Scope()->ParamScope();
    auto *decl = Allocator()->New<ParameterDecl>(MANDATORY_PARAM_THIS);
    decl->BindNode(thisParam_);
    auto *receiver = Allocator()->New<LocalVariable>(decl, VariableFlags::NONE);
    receiver->SetScope(scope);
    scope->Params().insert(scope->Params().begin(), receiver);
    scope->InsertBinding(decl->Name(), receiver);
    return receiver;
}

void Binder::HandleCustomNodes(ir::AstNode *childNode)
{
    switch (childNode->Type()) {
        case ir::AstNodeType::TYPE_REFERENCE: {
            return BuildTypeReference(childNode->AsTypeReference());
        }
        case ir::AstNodeType::TS_INTERFACE_DECLARATION: {
            RegisterRecord(childNode->AsTSInterfaceDeclaration());
            return ResolveObjectDeclaration(childNode);
        }
        case ir::AstNodeType::TS_ENUM_DECLARATION: {
            return ResolveEnumDeclaration(childNode->AsTSEnumDeclaration());
        }
        case ir::AstNodeType::IMPORT_DECLARATION:
        case ir::AstNodeType::EXPORT_NAMED_DECLARATION:
        case ir::AstNodeType::REEXPORT_STATEMENT:
            // Imports are bound once per module before any signature or body.
            return;
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            return BuildMemberExpression(childNode->AsMemberExpression());
        }
        case ir::AstNodeType::METHOD_DEFINITION: {
            return BuildMethodDefinition(childNode->AsMethodDefinition());
        }
        case ir::AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION: {
            return BuildNewClassInstanceExpression(childNode->AsNewClassInstanceExpression());
        }
        case ir::AstNodeType::PARAMETER_EXPRESSION: {
            auto *parameter = childNode->AsParameterExpression();
            if (auto *annotation = parameter->TypeAnnotation()) {
                ResolveReference(annotation);
            }
            if (parameter->HasAnnotations()) {
                for (auto *annotation : parameter->Annotations()) {
                    ResolveReference(annotation);
                }
            }
            // Imported source can still contain an unlowered default.
            if (auto *initializer = parameter->Initializer()) {
                auto scopeCtx = LexicalScope<Scope>::Enter(this, parameter->Variable()->GetScope());
                ResolveReference(initializer);
            }
            return;
        }
        case ir::AstNodeType::FUNCTION_TYPE: {
            auto *type = childNode->AsFunctionType();
            auto signature = LexicalScope<Scope>::Enter(this, type->Scope()->Parent());
            return ResolveReferences(type);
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
    const auto funcName = util::Helpers::FunctionName(func);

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

void Binder::BuildNewClassInstanceExpression(ir::NewClassInstanceExpression *classInstance)
{
    ResolveReference(classInstance->GetTypeRef());

    for (auto *arg : classInstance->GetArguments()) {
        ResolveReference(arg);
    }
}

void Binder::ThrowError(const lexer::SourcePosition &pos, const diagnostic::DiagnosticKind &kind,
                        const util::DiagnosticMessageParams &params) const
{
    GetContext()->diagnosticEngine->LogDiagnostic(kind, params, pos);
}

}  // namespace ark::es2panda::varbinder
