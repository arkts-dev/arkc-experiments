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
#include "checker/typePrinter.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/unionType.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/classDeclaration.h"
#include "unionLowering.h"
#include "util/nameMangler.h"
#include "varbinder/binder.h"

#include <algorithm>

namespace ark::es2panda::compiler {

static void ReplaceAll(std::string &str, std::string_view substr, std::string_view replacement)
{
    for (size_t pos = str.find(substr, 0); pos != std::string::npos; pos = str.find(substr, pos)) {
        str.replace(pos, substr.size(), replacement);
        pos += replacement.size();
    }
}

static std::string GetAccessClassName(const checker::UnionType *unionType)
{
    std::stringstream ss;
    checker::TypePrinter::Print(unionType, ss);
    std::string newName = util::NameMangler::CreateMangledNameForUnionProperty(ss.str());
    ReplaceAll(newName, "[]", "[$]$");
    return newName;
}

static ir::ClassDefinition *GetUnionAccessClass(public_lib::Context *ctx, varbinder::Binder *varbinder,
                                                std::string const &name)
{
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();
    // Create the name for the synthetic class node
    if (auto foundVar = checker->Scope()->FindLocal(util::StringView(name), varbinder::ResolveBindingOptions::BINDINGS);
        foundVar != nullptr) {
        return foundVar->Declaration()->Node()->AsClassDefinition();
    }
    util::UString unionFieldClassName(util::StringView(name), allocator);
    auto *ident = ctx->AllocNode<ir::Identifier>(unionFieldClassName.View(), allocator);
    auto [decl, var] = varbinder->NewVarDecl<varbinder::ClassDecl>(ident->Start(), ident->Name());
    ES2PANDA_ASSERT(ident != nullptr);
    ident->SetVariable(var);

    auto classCtx = varbinder::LexicalScope<varbinder::ClassScope>(varbinder);
    auto *classDef = ctx->AllocNode<ir::ClassDefinition>(
        ctx->Allocator(), ident, ir::ClassDefinitionModifiers::CLASS_DECL, ir::ModifierFlags::ABSTRACT);
    ES2PANDA_ASSERT(classDef != nullptr);
    classDef->SetScope(classCtx.GetScope());
    auto *classDecl = ctx->AllocNode<ir::ClassDeclaration>(classDef, allocator);
    ES2PANDA_ASSERT(classDecl != nullptr);
    classDef->Scope()->BindNode(classDecl->Definition());
    decl->BindNode(classDef);
    var->SetScope(classDef->Scope());

    varbinder->BuildClassDefinition(classDef);

    auto globalBlock = varbinder->Program()->Ast();
    classDecl->SetParent(globalBlock);
    globalBlock->AddStatement(classDecl);
    checker->Analyzer().CheckNode(classDecl);
    return classDef;
}

static ir::ParameterExpression *CloneParamAndProcessType(public_lib::Context *ctx, checker::Signature const *signature,
                                                         ir::ParameterExpression *declParam, size_t index)
{
    auto *allocator = ctx->Allocator();
    auto *newParam = declParam->Clone(allocator, nullptr)->AsParameterExpression();
    newParam->SetInitializer(nullptr);

    checker::Type *resolvedType = nullptr;
    auto *declSignature = (signature->Function() != nullptr) ? signature->Function()->Signature() : nullptr;

    if (declParam->IsRestParameter()) {
        auto *restVar = (declSignature != nullptr) ? declSignature->RestVar() : signature->RestVar();
        if (restVar != nullptr) {
            resolvedType = restVar->TsType();
        }
    } else {
        auto const &sigParams = (declSignature != nullptr) ? declSignature->Params() : signature->Params();
        if (index < sigParams.size() && sigParams[index] != nullptr) {
            resolvedType = sigParams[index]->TsType();
        }
    }

    if (resolvedType != nullptr) {
        auto *typeAnno = ctx->AllocNode<ir::OpaqueTypeNode>(resolvedType, allocator);
        newParam->SetTypeAnnotation(typeAnno);

        if (newParam->IsRestParameter()) {
            typeAnno->SetParent(newParam->RestParameter());
        } else if (newParam->Ident() != nullptr) {
            typeAnno->SetParent(newParam->Ident());
        } else {
            typeAnno->SetParent(newParam);
        }
    }
    return newParam;
}

static std::tuple<varbinder::LocalVariable *, checker::Signature const *> CreateNamedAccessMethod(
    public_lib::Context *ctx, varbinder::Binder *varbinder, ir::MemberExpression *expr, checker::Signature const *signature)
{
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    auto apparentType = checker->GetApparentType(checker->GetNonNullishType(expr->Object()->TsType()));
    ES2PANDA_ASSERT(apparentType != nullptr);
    auto unionType = apparentType->AsUnionType();
    auto *const accessClass = GetUnionAccessClass(ctx, varbinder, GetAccessClassName(unionType));
    auto methodName = expr->TsType()->AsMethodType()->Name();

    // Create method name for synthetic class
    auto *methodIdent = ctx->AllocNode<ir::Identifier>(methodName, allocator);

    ArenaVector<ir::Expression *> params {allocator->Adapter()};
    auto *sigFunc = signature->Function();
    ES2PANDA_ASSERT(sigFunc != nullptr);
    auto const &declParams = sigFunc->Params();

    for (size_t i = 0; i < declParams.size(); ++i) {
        auto *declParam = declParams[i]->AsParameterExpression();
        auto *newParam = CloneParamAndProcessType(ctx, signature, declParam, i);
        params.emplace_back(newParam);
    }

    auto *declSignature = (sigFunc != nullptr) ? sigFunc->Signature() : nullptr;
    auto *returnType = (declSignature != nullptr && declSignature->ReturnType() != nullptr)
                           ? declSignature->ReturnType()
                           : signature->ReturnType();
    auto *returnTypeAnno = ctx->AllocNode<ir::OpaqueTypeNode>(returnType, allocator);

    auto *func = ctx->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {
                       // CC-OFFNXT(G.FMT.02-CPP) project code style
                       nullptr, ir::FunctionSignature(nullptr, std::move(params), returnTypeAnno),
                       // CC-OFFNXT(G.FMT.02-CPP) project code style
                       ir::ScriptFunctionFlags::METHOD, ir::ModifierFlags::PUBLIC});
    ES2PANDA_ASSERT(func != nullptr && methodIdent != nullptr);
    func->SetIdent(methodIdent->Clone(allocator, nullptr));

    // Create the synthetic function node
    auto *funcExpr = ctx->AllocNode<ir::FunctionExpression>(func);

    // Create the synthetic method definition node
    auto *method =
        ctx->AllocNode<ir::MethodDefinition>(ir::MethodDefinitionKind::METHOD, methodIdent, funcExpr,
                                             ir::ModifierFlags::PUBLIC | ir::ModifierFlags::ABSTRACT, allocator, false);
    ArenaVector<ir::AstNode *> methodDecl {allocator->Adapter()};
    methodDecl.push_back(method);
    accessClass->AddProperties(std::move(methodDecl));

    {
        auto clsCtx =
            varbinder::LexicalScope<varbinder::ClassScope>::Enter(varbinder, accessClass->Scope()->AsClassScope());
        auto boundCtx = varbinder::BoundContext(varbinder->GetRecordTable(), accessClass, true);
        CheckLoweredNode(varbinder, checker, method);
    }
    ES2PANDA_ASSERT(method->Id() != nullptr && method->TsType() != nullptr);
    return {method->Id()->Variable()->AsLocalVariable(), method->TsType()->AsMethodType()->CallSignatures().front()};
}

static varbinder::LocalVariable *CreateNamedAccessProperty(public_lib::Context *ctx, varbinder::Binder *varbinder,
                                                           ir::MemberExpression *expr)
{
    auto *const allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();

    auto apparentType = checker->GetApparentType(checker->GetNonNullishType(expr->Object()->TsType()));
    ES2PANDA_ASSERT(apparentType != nullptr);
    auto unionType = apparentType->AsUnionType();
    auto *const accessClass = GetUnionAccessClass(ctx, varbinder, GetAccessClassName(unionType));
    auto propName = expr->Property()->AsIdentifier()->Name();
    auto fieldType = expr->TsType();
    auto uncheckedType = expr->UncheckedType();
    auto *typeToSet = uncheckedType == nullptr ? fieldType : uncheckedType;

    // Create field name for synthetic class
    auto *fieldIdent = ctx->AllocNode<ir::Identifier>(propName, allocator);

    // Create the synthetic class property node
    auto *field =
        ctx->AllocNode<ir::ClassProperty>(fieldIdent, nullptr, nullptr, ir::ModifierFlags::PUBLIC, allocator, false);
    ES2PANDA_ASSERT(field != nullptr);
    // Add the declaration to the scope
    auto [decl, var] = varbinder->NewVarDecl<varbinder::LetDecl>(fieldIdent->Start(), fieldIdent->Name());
    var->AddFlag(varbinder::VariableFlags::PROPERTY);
    var->SetTsType(typeToSet);
    fieldIdent->SetVariable(var);
    field->SetTsType(typeToSet);
    decl->BindNode(field);

    ArenaVector<ir::AstNode *> fieldDecl {allocator->Adapter()};
    fieldDecl.push_back(field);
    accessClass->AddProperties(std::move(fieldDecl));
    return var->AsLocalVariable();
}

static varbinder::LocalVariable *CreateNamedAccess(public_lib::Context *ctx, varbinder::Binder *varbinder,
                                                   ir::MemberExpression *expr)
{
    auto type = expr->TsType();
    auto name = expr->Property()->AsIdentifier()->Name();
    auto *checker = ctx->GetChecker();
    auto *apparentType = checker->GetApparentType(checker->GetNonNullishType(expr->Object()->TsType()));
    ES2PANDA_ASSERT(apparentType != nullptr);
    auto unionType = apparentType->AsUnionType();
    auto *const accessClass = GetUnionAccessClass(ctx, varbinder, GetAccessClassName(unionType));
    auto *classScope = accessClass->Scope()->AsClassScope();

    if (auto *var = classScope->FindLocal(name, varbinder::ResolveBindingOptions::ALL_NON_STATIC); var != nullptr) {
        return var->AsLocalVariable();
    }

    // arrow type fields should be processed as property access not method invocation
    if (type->IsMethodType() && !type->IsArrowType()) {
        auto parent = expr->Parent()->AsCallExpression();
        ES2PANDA_ASSERT(parent->Callee() == expr && parent->Signature()->HasFunction());

        auto [var, sig] = CreateNamedAccessMethod(ctx, varbinder, expr, parent->Signature());
        parent->AsCallExpression()->SetSignature(sig);
        return var;
    }

    // Enter the union filed class instance field scope
    auto fieldCtx = varbinder::LexicalScope<varbinder::LocalScope>::Enter(varbinder, classScope->InstanceFieldScope());
    return CreateNamedAccessProperty(ctx, varbinder, expr);
}

static void HandleUnionPropertyAccess(public_lib::Context *ctx, varbinder::Binder *vbind, ir::MemberExpression *expr)
{
    if (expr->PropVar() != nullptr) {
        return;
    }

    expr->SetPropVar(CreateNamedAccess(ctx, vbind, expr));
    ES2PANDA_ASSERT(expr->PropVar() != nullptr);
}

bool UnionLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively([ctx = Context()](ir::AstNode *ast) -> ir::AstNode * {
        if (ast->IsMemberExpression() && ast->AsMemberExpression()->Object()->TsType() != nullptr) {
            auto *checker = ctx->GetChecker();
            auto *objType =
                checker->GetApparentType(checker->GetNonNullishType(ast->AsMemberExpression()->Object()->TsType()));
            if (objType->IsUnionType()) {
                HandleUnionPropertyAccess(ctx, checker->Binder(), ast->AsMemberExpression());
                return ast;
            }
        }

        return ast;
    });

    return true;
}

bool UnionLowering::PostconditionForProgram(const parser::Program *program)
{
    auto *checker = Context()->GetChecker();
    bool current = !program->Ast()->IsAnyChild([checker](ir::AstNode *ast) {
        if (!ast->IsMemberExpression() || ast->AsMemberExpression()->Object()->TsType() == nullptr) {
            return false;
        }
        auto *objType =
            checker->GetApparentType(checker->GetNonNullishType(ast->AsMemberExpression()->Object()->TsType()));
        auto *parent = ast->Parent();
        if (!parent->IsCallExpression() || parent->AsCallExpression()->Signature() == nullptr ||
            parent->AsCallExpression()->Signature()->HasFunction()) {
            return false;
        }
        return objType->IsUnionType() && ast->AsMemberExpression()->PropVar() == nullptr;
    });
    if (!current || Options()->GetCompilationMode() != CompilationMode::GEN_STD_LIB) {
        return current;
    }

    return true;
}

}  // namespace ark::es2panda::compiler
