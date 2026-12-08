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

#include "checker/checker.h"
#include "checker/typeCreation.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/objectType.h"
#include "compiler/lowering/ets/asyncMethodLowering.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/typeNode.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

namespace ark::es2panda::compiler {

std::string_view AsyncMethodLowering::Name() const
{
    return "AsyncMethodLowering";
}

static void CreateFuncDecl(checker::Checker *checker, ir::MethodDefinition *func, varbinder::LocalScope *scope)
{
    auto *allocator = checker->Allocator();
    auto *varBinder = checker->Binder();
    // Add the function declarations to the lambda class scope
    auto ctx = varbinder::LexicalScope<varbinder::LocalScope>::Enter(varBinder, scope);
    ES2PANDA_ASSERT(func->Id() != nullptr);
    varbinder::Variable *var = scope->FindLocal(func->Id()->Name(), varbinder::ResolveBindingOptions::ALL_DECLARATION);
    if (var == nullptr) {
        var = std::get<1>(
            varBinder->NewVarDecl<varbinder::FunctionDecl>(func->Id()->Start(), allocator, func->Id()->Name(), func));
    }
    var->AddFlag(varbinder::VariableFlags::METHOD);
    var->SetScope(ctx.GetScope());
    func->Function()->Id()->SetVariable(var);
}

static ir::TypeReference *CreateAsyncImplMethodReturnTypeAnnotation(checker::Checker *checker,
                                                                    ir::ScriptFunction *asyncFunc)
{
    // Set impl method return type "Object" because it may return Promise as well as Promise parameter's type
    auto *objectId =
        checker->AllocNode<ir::Identifier>(compiler::Signatures::BUILTIN_OBJECT_CLASS, checker->Allocator());
    checker->Binder()->LookupTypeReference(objectId);

    auto *returnTypeAnn = checker->AllocNode<ir::TypeReference>(
        checker->AllocNode<ir::TypeReferencePart>(objectId, nullptr, nullptr, checker->Allocator()),
        checker->Allocator());
    ES2PANDA_ASSERT(returnTypeAnn != nullptr);
    objectId->SetParent(returnTypeAnn->Part());
    returnTypeAnn->Part()->SetParent(returnTypeAnn);

    auto *asyncFuncRetTypeAnn = asyncFunc->ReturnTypeAnnotation();
    auto *promiseType = [checker](ir::TypeNode *type) {
        if (type != nullptr) {
            return checker::TypeResolver(checker).Resolve(type)->AsObjectType();
        }
        return checker->GlobalBuiltinPromiseType()->AsObjectType();
    }(asyncFuncRetTypeAnn);
    auto *retType = checker::CreateUnionType(checker, {promiseType, promiseType->AsObjectType()->TypeArguments()[0]});
    returnTypeAnn->SetTsType(retType);
    return returnTypeAnn;
}

// LEGACY async construction copies checked parameter bindings and remaps the
// moved body manually. It does not establish a new parameter contract. Keep this
// protocol confined to async lowering until generated method construction owns
// ordinary binding/checking end to end; checker clients must not reuse it as a
// substitute for checking newly created syntax.
static varbinder::FunctionParamScope *CopyAsyncParameters(
    checker::Checker *checker, const ArenaVector<ir::Expression *> &params, ArenaVector<ir::Expression *> &outParams,
    ArenaUnorderedMap<varbinder::Variable *, varbinder::Variable *> &paramVarMap)
{
    auto paramCtx = varbinder::LexicalScope<varbinder::FunctionParamScope>(checker->Binder());

    for (auto *const it : params) {
        auto *const paramOld = it->AsParameterExpression();

        auto *typeOld = paramOld->Clone(checker->Allocator(), paramOld->Parent());
        ES2PANDA_ASSERT(typeOld != nullptr);
        auto *const paramNew = typeOld->AsParameterExpression();

        varbinder::Variable *var = checker->Binder()->AddParamDecl(paramNew);
        auto *paramType = paramOld->Variable()->TsType();
        var->SetTsType(paramType);
        var->SetScope(paramCtx.GetScope());

        paramNew->SetVariable(var);
        paramNew->SetTsType(paramType);

        if (auto *newTypeAnno = paramNew->TypeAnnotation(); newTypeAnno != nullptr) {
            newTypeAnno->SetTsType(paramOld->TypeAnnotation()->TsType());
            compiler::ScopesInitPhase::RunExternalNode(newTypeAnno, checker->Binder());
        }

        paramVarMap.emplace(paramOld->Ident()->Variable(), var);
        outParams.emplace_back(paramNew);
    }

    return paramCtx.GetScope();
}

static ir::MethodDefinition *CreateAsyncImplMethod(checker::Checker *checker, ir::MethodDefinition *asyncMethod,
                                                   ir::ClassDefinition *classDef)
{
    util::UString implName(checker->GetAsyncImplName(asyncMethod), checker->Allocator());
    ir::ModifierFlags modifiers = asyncMethod->Modifiers();
    // clear ASYNC flag for implementation
    modifiers &= ~ir::ModifierFlags::ASYNC;
    // impl method is synthetic with a mangled name, override was already verified on the original method
    modifiers &= ~ir::ModifierFlags::OVERRIDE;
    ir::ScriptFunction *asyncFunc = asyncMethod->Function();
    ES2PANDA_ASSERT(asyncFunc != nullptr);
    ir::ScriptFunctionFlags flags = ir::ScriptFunctionFlags::METHOD;

    if (asyncFunc->IsProxy()) {
        flags |= ir::ScriptFunctionFlags::PROXY;
    }

    if (asyncFunc->HasReturnStatement()) {
        flags |= ir::ScriptFunctionFlags::HAS_RETURN;
    }

    asyncMethod->AddModifiers(ir::ModifierFlags::NATIVE);
    asyncFunc->AddModifiers(ir::ModifierFlags::NATIVE);
    // Create async_impl method copied from CreateInvokeFunction
    auto scopeCtx =
        varbinder::LexicalScope<varbinder::ClassScope>::Enter(checker->Binder(), classDef->Scope()->AsClassScope());
    auto *body = asyncFunc->Body();
    ArenaVector<ir::Expression *> params(checker->Allocator()->Adapter());
    ArenaUnorderedMap<varbinder::Variable *, varbinder::Variable *> oldParam2NewParamMap(
        checker->Allocator()->Adapter());
    varbinder::FunctionParamScope *paramScope =
        CopyAsyncParameters(checker, asyncFunc->Params(), params, oldParam2NewParamMap);
    body->IterateRecursively([&oldParam2NewParamMap](ir::AstNode *astNode) -> void {
        if (oldParam2NewParamMap.find(astNode->Variable()) != oldParam2NewParamMap.end()) {
            astNode->SetVariable(oldParam2NewParamMap.at(astNode->Variable()));
        }
    });

    ir::TypeReference *returnTypeAnn = nullptr;

    if (!asyncFunc->Signature()->HasSignatureFlag(checker::SignatureFlags::INFERRED_RETURN_TYPE)) {
        returnTypeAnn = CreateAsyncImplMethodReturnTypeAnnotation(checker, asyncFunc);
    }  // NOTE(vpukhov): #19874 - returnTypeAnn is not set

    ir::MethodDefinition *implMethod =
        checker->CreateMethod(implName.View(), modifiers, flags, std::move(params), paramScope, returnTypeAnn, body);
    asyncFunc->SetBody(nullptr);

    if (returnTypeAnn != nullptr) {
        returnTypeAnn->SetParent(implMethod->Function());
    }

    implMethod->Function()->AddFlag(ir::ScriptFunctionFlags::ASYNC_IMPL);
    implMethod->SetParent(asyncMethod->Parent());
    return implMethod;
}

static void BuildProxyMethod(varbinder::Binder *binder, const ir::ScriptFunction *func,
                             const util::StringView &containingClassName, bool isExternal)
{
    ES2PANDA_ASSERT(!containingClassName.Empty() && func != nullptr);
    func->Scope()->BindName(containingClassName);

    if (!func->IsAsyncFunc() && !isExternal) {
        binder->FunctionScopes().push_back(func->Scope());
    }
}

static void ReparentAsyncBodyScopes(ir::AstNode *body, varbinder::FunctionScope *source,
                                    varbinder::FunctionScope *target)
{
    // The implementation already owns the body node. Move each lexical
    // scope that still reaches the original function or its parameters.
    body->IterateRecursively([&](ir::AstNode *child) {
        if (!child->IsScopeBearer()) {
            return;
        }
        for (auto *scope = child->Scope(); scope != nullptr && scope != target; scope = scope->Parent()) {
            auto *parent = scope->Parent();
            if (parent == source || parent == source->ParamScope()) {
                scope->SetParent(target);
                return;
            }
        }
    });
}

static ir::MethodDefinition *CreateAsyncProxy(checker::Checker *checker, ir::MethodDefinition *asyncMethod,
                                              ir::ClassDefinition *classDef)
{
    ir::ScriptFunction *asyncFunc = asyncMethod->Function();
    ES2PANDA_ASSERT(asyncFunc != nullptr);

    ir::MethodDefinition *implMethod = CreateAsyncImplMethod(checker, asyncMethod, classDef);
    ES2PANDA_ASSERT(implMethod != nullptr && implMethod->Function() != nullptr && implMethod->Id() != nullptr);
    varbinder::FunctionScope *implFuncScope = implMethod->Function()->Scope();
    for (auto *decl : asyncFunc->Scope()->Decls()) {
        auto res = asyncFunc->Scope()->Bindings().find(decl->Name());
        ES2PANDA_ASSERT(res != asyncFunc->Scope()->Bindings().end());
        auto *const var = std::get<1>(*res);
        var->SetScope(implFuncScope);
        implFuncScope->Decls().push_back(decl);
        implFuncScope->InsertBinding(decl->Name(), var);
    }

    ReparentAsyncBodyScopes(implMethod->Function()->Body(), asyncFunc->Scope(), implFuncScope);

    bool isStatic = asyncMethod->HasAnyModifier(ir::ModifierFlags::STATIC);
    if (isStatic) {
        CreateFuncDecl(checker, implMethod, classDef->Scope()->AsClassScope()->StaticMethodScope());
    } else {
        CreateFuncDecl(checker, implMethod, classDef->Scope()->AsClassScope()->InstanceMethodScope());
    }
    implMethod->Id()->SetVariable(implMethod->Function()->Id()->Variable());

    BuildProxyMethod(checker->Binder(), implMethod->Function(), classDef->InternalName(), asyncFunc->IsExternal());
    implMethod->SetParent(asyncMethod->Parent());

    return implMethod;
}

static void ComposeAsyncImplMethod(checker::Checker *checker, ir::MethodDefinition *node)
{
    ES2PANDA_ASSERT(checker->FindAncestorGivenByType(node, ir::AstNodeType::CLASS_DEFINITION));
    auto *classDef = checker->FindAncestorGivenByType(node, ir::AstNodeType::CLASS_DEFINITION)->AsClassDefinition();
    ir::MethodDefinition *implMethod = CreateAsyncProxy(checker, node, classDef);

    checker->Analyzer().CheckNode(implMethod);
    node->SetAsyncPairMethod(implMethod);
    node->Function()->SetAsyncPairMethod(implMethod->Function());

    ES2PANDA_ASSERT(node->Function() != nullptr);
    if (node->Function()->IsOverload() && node->BaseOverloadMethod()->AsyncPairMethod() != nullptr) {
        auto *baseOverloadImplMethod = node->BaseOverloadMethod()->AsyncPairMethod();
        ES2PANDA_ASSERT(implMethod->Function() != nullptr && baseOverloadImplMethod->Function() != nullptr);
        implMethod->Function()->Id()->SetVariable(baseOverloadImplMethod->Function()->Id()->Variable());
        baseOverloadImplMethod->AddOverload(implMethod);
        implMethod->SetParent(baseOverloadImplMethod);
    } else if (node->Function()->IsOverload() && node->BaseOverloadMethod()->AsyncPairMethod() == nullptr) {
        // If it's base overload function doesnot marked as async,
        // then current AsyncImpl should be treated as AsyncPairMethod in base overload.
        node->BaseOverloadMethod()->SetAsyncPairMethod(implMethod);
        classDef->EmplaceBody(implMethod);
    } else {
        classDef->EmplaceBody(implMethod);
    }
}

static void HandleMethod(checker::Checker *checker, ir::MethodDefinition *node)
{
    ES2PANDA_ASSERT(!node->TsType()->IsTypeError());

    if (node->Function() != nullptr && (node->Function()->IsAsyncFunc() && !node->Function()->IsProxy()) &&
        !node->Function()->IsExternal()) {
        ComposeAsyncImplMethod(checker, node);
    }

    for (auto overload : node->Overloads()) {
        HandleMethod(checker, overload);
    }
}

static void UpdateClassDefintion(checker::Checker *checker, ir::ClassDefinition *classDef)
{
    checker::FlowScope flow(checker->Analyzer());
    for (auto *it : classDef->Body()) {
        if (it->IsMethodDefinition()) {
            HandleMethod(checker, it->AsMethodDefinition());
        }
    }
}

bool AsyncMethodLowering::PerformForProgram(parser::Program *program)
{
    if (Context()->config->options->IsStacklessCoros()) {
        return true;
    }

    checker::Checker *const checker = Context()->GetChecker();

    ir::NodeTransformer handleClassAsyncMethod = [checker](ir::AstNode *const ast) {
        if (ast->IsClassDefinition()) {
            UpdateClassDefintion(checker, ast->AsClassDefinition());
        }
        return ast;
    };

    program->Ast()->TransformChildrenRecursively(handleClassAsyncMethod);

    return true;
}
}  // namespace ark::es2panda::compiler
