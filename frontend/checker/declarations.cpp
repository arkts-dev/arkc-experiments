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
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/objectMembers.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/defaultParametersLowering.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/functionType.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::checker {

static bool HasReturnValue(ir::AstNode const *body)
{
    std::vector<ir::AstNode const *> work {body};
    while (!work.empty()) {
        auto *node = work.back();
        work.pop_back();
        if (node->IsReturnStatement() && node->AsReturnStatement()->Argument() != nullptr) {
            return true;
        }
        if (!node->IsScriptFunction()) {
            node->Iterate([&work](auto *child) { work.push_back(child); });
        }
    }
    return false;
}

Signature const *ComposeSignature(Checker *checker, ir::ScriptFunction *func, SignatureInfo *signatureInfo, Type *returnType,
                                  varbinder::Variable *nameVar, bool implicitReceiver)
{
    auto *owner = util::Helpers::GetContainingObjectType(func);
    auto flags = implicitReceiver ? SignatureFlags::EXTENSION_FUNCTION : SignatureFlags::NO_OPTS;
    if (func->BridgeDeclaration() != nullptr) {
        flags |= SignatureFlags::BRIDGE;
    }
    const auto *returnTypeAnnotation = func->ReturnTypeAnnotation();
    // A named function with no value returns has its default result type
    // before checking its body. The body still has to be checked normally.
    if (returnTypeAnnotation == nullptr && func->HasBody() && (func->IsArrow() || HasReturnValue(func->Body()))) {
        flags |= SignatureFlags::NEED_RETURN_TYPE;
    }
    if (returnTypeAnnotation != nullptr && returnTypeAnnotation->IsTSThisType()) {
        flags |= SignatureFlags::THIS_RETURN_TYPE;
    }
    if (owner != nullptr && owner->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL)) {
        flags |= SignatureFlags::FINAL;
    }
    return checker->CreateSignature(signatureInfo, returnType, func, flags, owner, nameVar);
}

Type *ComposeReturnType(Checker *checker, ir::TypeNode *typeAnnotation, bool isAsync)
{
    if (typeAnnotation != nullptr) {
        return checker::TypeResolver(checker).Resolve(typeAnnotation);
    }
    return isAsync ? checker->CreatePromiseOf(checker->GlobalUndefinedType()) : checker->GlobalUndefinedType();
}

static Type *ResolveParameterType(Checker *checker, ir::ParameterExpression *param)
{
    if (param->TypeAnnotation() != nullptr) {
        auto *type = TypeResolver(checker).Resolve(param->TypeAnnotation());
        return param->IsOptional() ? CreateUnionType(checker, {type, checker->GlobalUndefinedType()}) : type;
    }
    if (auto *type = param->Ident()->TsType(); type != nullptr) {
        return type;
    }
    if (!param->Ident()->IsErrorPlaceHolder()) {
        checker->LogError(diagnostic::INFER_FAILURE_FUNC_PARAM, {param->Ident()->Name()}, param->Start());
    }
    return checker->GlobalTypeError();
}

static bool AppendSignatureInfoParam(Checker *checker, SignatureInfo *info, ir::ParameterExpression *param)
{
    auto *variable = param->Ident()->Variable();
    if (variable == nullptr) {
        return false;
    }
    auto *type = ResolveParameterType(checker, param);
    if (param->IsRestParameter()) {
        auto *container = RestParameterContainer(type);
        if (container == nullptr || (!container->IsTypeError() && !container->IsAnyArrayOrTupleType())) {
            checker->LogError(diagnostic::ONLY_ARRAY_OR_TUPLE_FOR_REST, {}, param->Start());
            type = checker->GlobalTypeError();
        } else if (container->IsTupleType() && container->AsTupleType()->GetTupleSize() != 0U) {
            // A nonempty tuple suffix makes every preceding position required.
            info->minArgCount = static_cast<uint32_t>(info->params.size());
        }
    }
    param->Ident()->SetTsType(type);
    variable->SetTsType(type);
    auto *parameter = checker->Allocator()->New<SignatureParameter>(variable->AsLocalVariable());
    if (param->IsRestParameter()) {
        info->restVar = parameter;
        return true;
    }
    info->params.push_back(parameter);
    if (!param->IsOptional()) {
        ++info->minArgCount;
    }
    ERROR_SANITY_CHECK(checker,
                       !param->IsOptional() || type->IsTypeError() ||
                           checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), type),
                       return false);
    return true;
}

static bool InitializeSignatureTypeParameters(Checker *checker, SignatureInfo *signatureInfo,
                                              ir::TSTypeParameterDeclaration *typeParams)
{
    if (typeParams == nullptr) {
        return true;
    }

    auto [typeParamTypes, ok] = checker->CreateUnconstrainedTypeParameters(typeParams);
    ES2PANDA_ASSERT(signatureInfo != nullptr);
    signatureInfo->typeParams = std::move(typeParamTypes);
    if (ok) {
        ok = checker->PrecheckTypeParameterConstraintCycles(typeParams);
    }
    if (!ok) {
        // A rejected declaration has no published parameter bounds. Do not
        // publish an invocable signature containing those unfinished binders.
        return false;
    }
    checker->AssignTypeParameterConstraints(typeParams);
    return true;
}

static bool AppendSignatureInfoParams(Checker *checker, SignatureInfo *signatureInfo,
                                      ArenaVector<ir::Expression *> const &params)
{
    for (auto *const paramExpr : params) {
        if (!paramExpr->IsParameterExpression()) {
            ES2PANDA_ASSERT(checker->IsAnyError());
            return false;
        }

        auto *const param = paramExpr->AsParameterExpression();
        checker->CheckAnnotations(param);
        if (!AppendSignatureInfoParam(checker, signatureInfo, param)) {  // #23134
            ES2PANDA_ASSERT(checker->IsAnyError());
            return false;
        }
    }

    return true;
}

bool MatchesAnnotation(ArenaVector<ir::AnnotationUsage *> const &annotations, plugin::AnnotationMatch match)
{
    for (auto *usage : annotations) {
        auto *id = usage->GetBaseName();
        auto *binding = id == nullptr ? nullptr : id->Variable();
        auto *decl = binding == nullptr ? nullptr : binding->Declaration()->Node();
        if (decl == nullptr || !decl->IsAnnotationDeclaration() || decl->Program() == nullptr) {
            continue;
        }
        auto name = decl->AsAnnotationDeclaration()->GetBaseName()->Name().Utf8();
        if (match({decl->Program()->ModuleName(), name})) {
            return true;
        }
    }
    return false;
}

// A property or parameter annotation qualifies the outer callable only.
// Getter and setter annotations apply to the value crossing the accessor.
static bool QualifiesCallback(ir::AstNode const *node, plugin::AnnotationMatch match)
{
    auto *parent = node->Parent();
    while (parent != nullptr && (parent->IsIdentifier() || parent->IsUnionType() || parent->IsVariableDeclarator())) {
        parent = parent->Parent();
    }
    if (parent == nullptr) {
        return false;
    }
    if (auto *parameter = compiler::ParameterForDefaultInitializer(parent)) {
        parent = parameter;
    }
    if (parent->IsParameterExpression()) {
        auto *owner = parent->Parent();
        return MatchesAnnotation(parent->AsParameterExpression()->Annotations(), match) ||
               (owner != nullptr && owner->IsScriptFunction() && owner->AsScriptFunction()->IsSetter() &&
                MatchesAnnotation(owner->AsScriptFunction()->Annotations(), match));
    }
    if (parent->IsScriptFunction() && parent->AsScriptFunction()->IsGetter()) {
        return MatchesAnnotation(parent->AsScriptFunction()->Annotations(), match);
    }
    if (parent->IsClassProperty()) {
        return MatchesAnnotation(parent->AsClassProperty()->Annotations(), match);
    }
    if (parent->IsTSTypeAliasDeclaration()) {
        return MatchesAnnotation(parent->AsTSTypeAliasDeclaration()->Annotations(), match);
    }
    return parent->IsVariableDeclaration() && MatchesAnnotation(parent->AsVariableDeclaration()->Annotations(), match);
}

static bool HasCallableAnnotation(ir::AstNode const *node, plugin::AnnotationMatch match)
{
    if (node->IsScriptFunction()) {
        auto *function = node->AsScriptFunction();
        auto *parent = node->Parent();
        return !function->IsGetterOrSetter() &&
               (MatchesAnnotation(function->Annotations(), match) ||
                (parent != nullptr && parent->IsArrowFunctionExpression() &&
                 MatchesAnnotation(parent->AsArrowFunctionExpression()->Annotations(), match)));
    }
    if (node->IsFunctionType()) {
        return MatchesAnnotation(node->AsFunctionType()->Annotations(), match) || QualifiesCallback(node, match);
    }
    return node->IsTypeReference() &&
           (MatchesAnnotation(node->AsTypeReference()->Annotations(), match) || QualifiesCallback(node, match));
}

plugin::CallableKind const *DeclaredCallableKind(Checker *checker, ir::AstNode const *node)
{
    auto *context = checker->Binder()->GetContext();
    if (context == nullptr || context->callableKinds.empty()) {
        return nullptr;
    }
    auto declared = context->declaredCallableKinds.find(node);
    if (declared != context->declaredCallableKinds.end()) {
        return declared->second;
    }
    for (auto *kind : context->callableKinds) {
        if (HasCallableAnnotation(node, kind->matches)) {
            return kind;
        }
    }
    return nullptr;
}

SignatureInfo *ComposeSignatureInfo(Checker *checker, ir::AstNode const *node,
                                    ir::TSTypeParameterDeclaration *typeParams,
                                    ArenaVector<ir::Expression *> const &params)
{
    auto *const signatureInfo = checker->CreateSignatureInfo();
    signatureInfo->kind = DeclaredCallableKind(checker, node);
    if (!InitializeSignatureTypeParameters(checker, signatureInfo, typeParams)) {
        return nullptr;
    }

    if (!AppendSignatureInfoParams(checker, signatureInfo, params)) {
        return nullptr;
    }

    return signatureInfo;
}

static void ValidateMainSignature(Checker *checker, ir::ScriptFunction *func)
{
    if (func->Params().size() >= 2U) {
        checker->LogDiagnostic(diagnostic::MAIN_INVALID_ARG_COUNT, {}, func->Start());
        return;
    }

    if (func->Params().size() == 1) {
        auto const *const param = func->Params()[0]->AsParameterExpression();

        if (param->IsRestParameter()) {
            checker->LogDiagnostic(diagnostic::MAIN_WITH_REST, {}, param->Start());
        }

        const auto paramType = param->Variable()->TsType();
        if (!paramType->IsArrayType() || !paramType->AsArrayType()->ElementType()->IsStringType()) {
            checker->LogDiagnostic(diagnostic::MAIN_PARAM_NOT_ARR_OF_STRING, {}, param->Start());
        }
    }
}

// A trailing extension lambda can refer to its implicit receiver via this.
// Other omitted parameters bind no names. Reuse their immutable signature
// entries and give them fresh names only when emitting the callee.
static void CompleteLambdaParameters(Checker *checker, ir::ScriptFunction *func, SignatureInfo *info,
                                     Signature const *context, bool implicitReceiver)
{
    if (implicitReceiver) {
        ES2PANDA_ASSERT(info->params.empty());
        auto *allocator = checker->Allocator();
        auto *declaration = allocator->New<varbinder::ParameterDecl>(varbinder::Binder::MANDATORY_PARAM_THIS);
        declaration->BindNode(func);
        auto *variable = allocator->New<varbinder::LocalVariable>(
            declaration, varbinder::VariableFlags::LOCAL | varbinder::VariableFlags::VAR);
        variable->SetScope(func->Scope()->ParamScope());
        variable->SetTsType(context->Params().front()->TsType());
        info->params.push_back(allocator->New<SignatureParameter>(variable));
        ++info->minArgCount;
    }
    for (size_t i = info->params.size(); i < context->ArgCount(); ++i) {
        info->params.push_back(context->Params()[i]);
        if (i < context->MinArgCount()) {
            info->minArgCount = i + 1;
        }
    }
}

void BuildFunctionSignature(Checker *checker, ir::ScriptFunction *func, Signature const *lambdaContext)
{
    ES2PANDA_ASSERT(func != nullptr);
    bool isArrow = func->IsArrow();
    // note(Ekko): For extenal function overload, need to not change ast tree, for arrow type, need perferred type.
    if (func->Signature() != nullptr && !isArrow) {
        return;
    }
    auto *nameVar = isArrow ? nullptr : func->Id()->Variable();
    auto funcName = nameVar == nullptr ? util::StringView() : nameVar->Name();

    if (func->IsConstructor() && func->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        checker->LogError(diagnostic::INVALID_DECORATOR_CONSTRUCTOR, {}, func->Start());
        return;
    }

    if ((func->IsConstructor() || !func->HasAnyModifier(ir::ModifierFlags::STATIC)) && !func->IsArrow()) {
        if (!func->Scope()->ParamScope()->Params().empty()) {
            func->Scope()->ParamScope()->Params().front()->SetTsType(util::Helpers::GetContainingObjectType(func));
        }
    }
    auto *signatureInfo = ComposeSignatureInfo(checker, func, func->TypeParams(), func->Params());

    Type *returnType = func->GetPreferredReturnType() != nullptr
                           ? func->GetPreferredReturnType()
                           : ComposeReturnType(checker, func->ReturnTypeAnnotation(), func->IsAsyncFunc());

    bool const implicitReceiver = lambdaContext != nullptr && lambdaContext->IsExtensionFunction() && !func->HasReceiver();
    if (lambdaContext != nullptr && signatureInfo != nullptr) {
        if (signatureInfo->kind == nullptr) {
            signatureInfo->kind = lambdaContext->Kind();
        }
        CompleteLambdaParameters(checker, func, signatureInfo, lambdaContext, implicitReceiver);
    }
    auto *signature = ComposeSignature(checker, func, signatureInfo, returnType, nameVar, implicitReceiver);
    if (signature == nullptr) {  // #23134
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }

    func->SetSignature(signature);

    if (funcName.Is(compiler::Signatures::MAIN)) {
        const auto *owner = util::Helpers::GetContainingClassDefinition(func);
        if (owner != nullptr && owner->IsGlobal()) {
            func->AddFlag(ir::ScriptFunctionFlags::ENTRY_POINT);
        }
    }
    if (func->IsEntryPoint()) {
        ValidateMainSignature(checker, func);
    }

    checker->Binder()->BuildFunctionName(func);
}

checker::MethodType *BuildMethodType(Checker *checker, ir::ScriptFunction *func)
{
    ES2PANDA_ASSERT(!func->IsArrow());
    ES2PANDA_ASSERT(func != nullptr);
    auto *ident = func->Id();
    MethodType *funcType = checker->Allocator()->New<MethodType>(
        checker->Types(), ident->Name(),
        ArenaVector<Signature const *> {{func->Signature()}, checker->Allocator()->Adapter()});
    funcType->SetVariable(ident->Variable());
    return funcType;
}

// A rest parameter and an array parameter occupy the same emitted slot. Keep
// the source redeclaration diagnostic when their full source types also agree.
static bool HaveSamePrimaryParameters(TypeRelation *relation, Signature const *first, Signature const *second)
{
    if (first->HasRestParameter() == second->HasRestParameter()) {
        // Report collisions between two rest declarations using their emitted signatures.
        return !first->HasRestParameter() && SignatureParametersIdentical(relation, first, second);
    }
    auto *rest = first->HasRestParameter() ? first : second;
    auto *fixed = first->HasRestParameter() ? second : first;
    if (rest->ArgCount() + 1U != fixed->ArgCount()) {
        return false;
    }
    for (size_t index = 0; index < rest->ArgCount(); ++index) {
        if (!relation->IsIdenticalTo(rest->Params()[index]->TsType(), fixed->Params()[index]->TsType())) {
            return false;
        }
    }
    return relation->IsIdenticalTo(rest->RestVar()->TsType(), fixed->Params().back()->TsType());
}

static bool HasInvalidParameter(Signature const *signature)
{
    return (signature->HasRestParameter() && ContainsTypeError(signature->RestVar()->TsType())) ||
           std::any_of(signature->Params().begin(), signature->Params().end(),
                       [](auto *parameter) { return ContainsTypeError(parameter->TsType()); });
}

static void CheckOverload(Checker *checker, MethodType const *method, Signature const *overload,
                          lexer::SourcePosition const &position)
{
    if (method->Name().Is(ERROR_LITERAL)) {
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }
    // Error types permit recovery through the relation. They cannot prove a redeclaration.
    if (HasInvalidParameter(overload)) {
        return;
    }
    auto const &signatures = method->CallSignatures();
    auto *primary = signatures.front();
    if (!HasInvalidParameter(primary) && HaveSamePrimaryParameters(checker->Relation(), primary, overload)) {
        checker->LogError(diagnostic::FUNCTION_REDECL_BY_TYPE_SIG, {method->Name().Utf8()}, position);
        return;
    }
    for (auto *signature : signatures) {
        if (HasInvalidParameter(signature)) {
            continue;
        }
        // A caller cannot select an overload by its own implicit inputs.
        // Compare emitted keys across kinds once their layouts are known.
        if (signature->Kind() != overload->Kind()) {
            if (VisibleParametersIdentical(checker->Relation(), signature, overload)) {
                checker->LogError(diagnostic::FUNCTION_REDECL_BY_TYPE_SIG, {method->Name().Utf8()}, position);
                return;
            }
            continue;
        }
        // Results and source fixed/rest syntax cannot distinguish overloads
        // whose emitted parameter lists coincide. Override checks run separately.
        if (RuntimeSignatureParametersIdentical(RuntimeSignature(signature), RuntimeSignature(overload))) {
            checker->LogError(diagnostic::FUNCTION_REDECL_BY_ASM_SIG, {method->Name().Utf8()}, position);
            return;
        }
    }
}

static MethodType *BuildOverloadGroup(Checker *checker, ir::MethodDefinition *method)
{
    auto *function = method->Function();
    function->Id()->SetVariable(method->Id()->Variable());
    BuildFunctionSignature(checker, function);
    if (function->Signature() == nullptr) {
        return nullptr;
    }
    auto *group = BuildMethodType(checker, function);
    if (method->BridgeDeclaration() != nullptr) {
        return group;
    }
    for (auto *overload : method->Overloads()) {
        // Runtime adapters have their own checked signature, outside the source overload group.
        if (overload->BridgeDeclaration() != nullptr) {
            continue;
        }
        auto *other = overload->Function();
        other->Id()->SetVariable(overload->Id()->Variable());
        BuildFunctionSignature(checker, other);
        auto *signature = other->Signature();
        if (signature == nullptr) {
            return nullptr;
        }
        CheckOverload(checker, group, signature, overload->Start());
        if (overload->TsType() == nullptr) {
            overload->SetTsType(BuildMethodType(checker, other));
        }
        group = group->WithAddedSignature(signature);
    }
    return group;
}

Type *BuildMethodSignature(Checker *checker, ir::MethodDefinition *method)
{
    if (method->TsType() == nullptr) {
        checker->Binder()->BindMethod(method);
        Type *group = BuildOverloadGroup(checker, method);
        if (group == nullptr) {
            group = checker->GlobalTypeError();
        }
        method->Id()->Variable()->SetTsType(group);
        method->SetTsType(group);
    }
    return method->TsType();
}

void CheckAmbientInitializer(Checker *checker, ir::Identifier *ident, ir::Expression *init, ir::ModifierFlags flags)
{
    if ((flags & ir::ModifierFlags::DECLARE) != 0 && (flags & ir::ModifierFlags::ABSTRACT) == 0 &&
        init != nullptr && !init->IsUndefinedLiteral()) {
        checker->LogError(diagnostic::INITIALIZERS_IN_AMBIENT_CONTEXTS, {ident->Name()}, init->Start());
    }
}

void ObjectMemberQuery::DeclareMembers(ObjectType const *owner)
{
    auto *decl = owner->GetDeclNode();
    if (decl == nullptr || !(decl->IsClassDefinition() || decl->IsTSInterfaceDeclaration())) {
        return;
    }
    auto *scope = decl->IsTSInterfaceDeclaration() ? decl->AsTSInterfaceDeclaration()->Scope()->AsClassScope()
                                                   : decl->AsClassDefinition()->Scope()->AsClassScope();
    ScopeContext context(checker_, scope);

    // Every name must be visible before a signature can recursively look up a sibling.
    bool const deferred = checker_->Binder()->CanDeferMembers(scope);
    std::vector<ir::MethodDefinition *> methods;
    auto declareMethods = [&](varbinder::LocalScope *members, PropertyType kind) {
        for (auto const &[_, variable] : members->Bindings()) {
            auto *node = variable->Declaration()->Node();
            if (!node->IsMethodDefinition()) {
                continue;
            }
            auto *method = node->AsMethodDefinition();
            if (method->Function()->IsProxy() || method->BridgeDeclaration() != nullptr) {
                continue;
            }
            variable->AddFlag(checker_->GetAccessFlagFromNode(node));
            if (!method->IsConstructor()) {
                Insert(owner, kind, variable->AsLocalVariable());
            }
            if (!deferred || method->Function()->HasBody()) {
                methods.push_back(method);
            }
        }
    };
    declareMethods(scope->InstanceMethodScope(), PropertyType::INSTANCE_METHOD);
    declareMethods(scope->StaticMethodScope(), PropertyType::STATIC_METHOD);

    auto declare = [&](varbinder::LocalScope *members, PropertyType kind) {
        for (auto const &[_, variable] : members->Bindings()) {
            auto *node = variable->Declaration()->Node();
            if (node->IsClassProperty()) {
                auto *field = node->AsClassProperty();
                CheckAmbientInitializer(checker_, field->Id(), field->Value(), field->Modifiers());
            }
            variable->AddFlag(checker_->GetAccessFlagFromNode(node));
            Insert(owner, kind, variable->AsLocalVariable());
        }
    };
    declare(scope->InstanceDeclScope(), PropertyType::INSTANCE_DECL);
    declare(scope->StaticDeclScope(), PropertyType::STATIC_DECL);
    declare(scope->TypeAliasScope(), PropertyType::STATIC_DECL);
    declare(scope->InstanceFieldScope(), PropertyType::INSTANCE_FIELD);
    declare(scope->StaticFieldScope(), PropertyType::STATIC_FIELD);

    for (auto *method : methods) {
        BuildMethodSignature(checker_, method);
    }
    if (!deferred && decl->IsClassDefinition() && decl->AsClassDefinition()->IsFromExternal()) {
        for (auto *fields : {scope->InstanceFieldScope(), scope->StaticFieldScope()}) {
            for (auto const &[_, field] : fields->Bindings()) {
                checker_->Analyzer().CheckNode(field->Declaration()->Node());
            }
        }
    }
}

static MethodType *ReplaceDeclarationSignature(MethodType *method, Signature const *header, Signature const *completed)
{
    auto const &original = method->CallSignatures();
    if (std::find(original.begin(), original.end(), header) == original.end()) {
        return method;
    }
    auto signatures = original;
    for (auto *&signature : signatures) {
        if (signature == header) {
            signature = completed;
        }
    }
    return method->WithSignatures(std::move(signatures));
}

void PublishDeclarationSignature(ir::ScriptFunction *function, Signature const *header)
{
    auto *completed = function->Signature();
    if (completed == header || function->IsArrow()) {
        return;
    }
    auto *variable = function->Id()->Variable();
    auto *group = variable != nullptr && variable->TsType() != nullptr && variable->TsType()->IsMethodType()
                      ? variable->TsType()->AsMethodType()
                      : nullptr;
    auto *updated = group != nullptr ? ReplaceDeclarationSignature(group, header, completed) : nullptr;
    auto updateDeclaration = [header, completed, group, updated](ir::AstNode *node) {
        if (node != nullptr && node->IsMethodDefinition()) {
            auto *method = node->AsMethodDefinition();
            if (method->TsType() != nullptr && method->TsType()->IsMethodType()) {
                auto *original = method->TsType()->AsMethodType();
                method->SetTsType(original == group ? updated : ReplaceDeclarationSignature(original, header, completed));
            }
        }
    };
    if (group != nullptr) {
        variable->SetTsType(updated);
        // An overload's name binding belongs to the root declaration, whose
        // group also owns this header. Replace that group's record as well as
        // the overload node's own record; neither group is editable in place.
        updateDeclaration(variable->Declaration()->Node());
    }
    auto *parent = function->Parent();
    if (parent != nullptr && parent->IsFunctionExpression()) {
        parent = parent->Parent();
    }
    updateDeclaration(parent);
    if (function->BridgeDeclaration() == nullptr) {
        ObjectMemberQuery::ReplaceDeclarationSignature(header, completed);
    }
}

FunctionBodyCheck::FunctionBodyCheck(Checker *checker, ir::ScriptFunction *function)
    : checker_(checker), function_(function), previous_(checker->root_.bodyCheck_)
{
    for (auto *body = previous_; body != nullptr; body = body->previous_) {
        if (body->function_ == function) {
            checker->LogError(diagnostic::RECURSIVE_RETURN_TYPE, {function->Id()->Name()}, function->Id()->Start());
            return;
        }
    }
    checker->root_.bodyCheck_ = this;
    entered_ = true;
}

FunctionBodyCheck::~FunctionBodyCheck()
{
    if (entered_) {
        ES2PANDA_ASSERT(checker_->root_.bodyCheck_ == this);
        checker_->root_.bodyCheck_ = previous_;
    }
}

Signature const *ResolveInferredReturnType(Checker *checker, Signature const *signature)
{
    if (!signature->HasFunction() || !signature->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE)) {
        return signature;
    }
    auto *function = signature->Function();
    if (function->IsConstructor()) {
        return signature;
    }
    if (!function->WasChecked() && function->Signature()->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE) &&
        !function->Signature()->ReturnType()->IsTypeError()) {
        // Only a result query can demand the body. The body check diagnoses
        // a result dependency on a declaration whose inference is still active.
        ir::AstNode *methodDef = function;
        while (!methodDef->IsMethodDefinition()) {
            methodDef = methodDef->Parent();
            ES2PANDA_ASSERT(methodDef != nullptr);
        }
        DoBodyTypeChecking(checker, methodDef->AsMethodDefinition(), function);
    }
    auto *definition = function->Signature();
    if (definition->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE)) {
        return signature;
    }
    return signature->WithInferredReturnType(checker->Relation(), definition);
}

bool MethodCanOverride(Checker *checker, Signature const *base, Signature const *derived)
{
    if (!SameTypeParameterBounds(checker, derived, base)) {
        return false;
    }
    auto *adapted = checker->AdjustForTypeParameters(base, derived);
    return adapted != nullptr && SignatureParametersIdentical(checker->Relation(), base, adapted) &&
           checker->Relation()->IsSubtypeOf(adapted->ReturnType(), base->ReturnType());
}

static Signature const *FindPublishedMethod(Checker *checker, ObjectType const *owner, ir::ScriptFunction const *function)
{
    auto *member = owner->GetOwnProperty(checker, PropertyType::INSTANCE_METHOD, function->Id()->Name());
    if (member == nullptr || !member->TsType()->IsMethodType()) {
        return nullptr;
    }
    auto const &group = member->TsType()->AsMethodType()->CallSignatures();
    auto it = std::find_if(group.begin(), group.end(),
                           [function](auto *sig) { return sig->HasFunction() && sig->Function() == function; });
    return it == group.end() ? nullptr : *it;
}

static Signature const *ApplyMethodTypeArguments(Checker *checker, Signature const *declaration, Span<Type *const> arguments)
{
    if (declaration->TypeParams().size() != arguments.size()) {
        return nullptr;
    }
    Substitution substitution;
    for (size_t i = 0; i < arguments.size(); ++i) {
        substitution.insert_or_assign(declaration->TypeParams()[i]->AsTypeParameter()->GetOriginal(), arguments[i]);
    }
    for (size_t i = 0; i < arguments.size(); ++i) {
        auto *bound = declaration->TypeParams()[i]->AsTypeParameter()->GetConstraintType();
        if (bound == nullptr ||
            !checker->Relation()->IsSubtypeOf(arguments[i], bound->Substitute(checker->Relation(), &substitution))) {
            return nullptr;
        }
    }
    return declaration->ApplyTypeArguments(checker->Relation(), &substitution);
}

std::optional<SignatureMatch> ProjectSelectedMethod(Checker *checker, ObjectType const *owner,
                                                    SignatureMatch const &match)
{
    auto *declaration = FindPublishedMethod(checker, owner, match.source->Function());
    if (declaration == nullptr || declaration->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE)) {
        return std::nullopt;
    }
    auto *applied = ApplyMethodTypeArguments(checker, declaration, match.typeArguments);
    return applied == nullptr ? std::nullopt
                              : std::optional {SignatureMatch {declaration, applied, match.typeArguments}};
}

MethodDeclaration FindSelectedMethod(Checker *checker, ObjectType const *receiver, SignatureMatch const &match)
{
    auto *function = match.source->Function();
    if (auto *method = FindPublishedMethod(checker, receiver, function); method != nullptr) {
        return {receiver, method};
    }
    // The declaration owner contains its own binders. Inspect the actual
    // inherited applications, so a selected Base<Int> member keeps Int even
    // when the receiver inherits Base through multiple declarations.
    auto *declaration = match.source->Owner()->GetDeclNode();
    for (auto *base : CollectSupertypes(receiver)) {
        if (base->GetDeclNode() != declaration) {
            continue;
        }
        auto *method = FindPublishedMethod(checker, base, function);
        if (method == nullptr) {
            continue;
        }
        if (method == match.source) {
            return {base, method};
        }
        // Publishing an inferred result can replace the selected header in
        // the member table. Match its completed application of the same declaration.
        auto *applied = ApplyMethodTypeArguments(checker, method, match.typeArguments);
        if (applied != nullptr && SignatureIsIdenticalTo(checker->Relation(), applied, match.applied)) {
            return {base, method};
        }
    }
    ES2PANDA_UNREACHABLE();
}

bool IsInterfaceDefaultMethod(Signature const *signature)
{
    // LEGACY: lowering represents an optional ambient property accessor with
    // both ABSTRACT and DEFAULT. Its declaration promises a default supplied by
    // the external interface, although no body is available in this compilation.
    // Preserve that declaration contract here; testing ABSTRACT alone would
    // incorrectly require every implementing class to redeclare the accessor.
    // This exception does not turn an ordinary abstract redeclaration into a
    // default and does not affect whether abstract class methods implement an
    // interface requirement. The contradictory lowering flags need a separate
    // cleanup across optional-property construction and materialization.
    return signature->Owner() != nullptr && signature->Owner()->IsInterface() &&
           (!signature->HasSignatureFlag(SignatureFlags::ABSTRACT) ||
            signature->HasSignatureFlag(SignatureFlags::DEFAULT));
}

std::vector<MethodDeclaration> MostSpecificInterfaceMethods(Checker *checker, Span<ObjectType const *const> interfaces,
                                                            ObjectType const *declaringInterface,
                                                            Signature const *required)
{
    ES2PANDA_ASSERT(declaringInterface->IsInterface() && required->HasFunction());
    std::vector<MethodDeclaration> candidates;
    for (auto *owner : interfaces) {
        if (!owner->IsInterface() || !checker->Relation()->IsSubtypeOf(owner, declaringInterface)) {
            continue;
        }
        auto *member = owner->GetOwnProperty(checker, PropertyType::INSTANCE_METHOD, required->Function()->Id()->Name());
        if (member == nullptr || !member->TsType()->IsMethodType()) {
            continue;
        }
        for (auto *method : member->TsType()->AsMethodType()->CallSignatures()) {
            if (method->HasFunction() && method->Owner()->GetDeclNode() == owner->GetDeclNode() &&
                !method->HasSignatureFlag(SignatureFlags::STATIC | SignatureFlags::PRIVATE | SignatureFlags::BRIDGE |
                                          SignatureFlags::CONSTRUCTOR) &&
                MethodCanOverride(checker, required, method)) {
                candidates.push_back({owner, method});
            }
        }
    }
    std::vector<MethodDeclaration> result;
    for (auto const &candidate : candidates) {
        bool shadowed = std::any_of(candidates.begin(), candidates.end(), [&](MethodDeclaration const &other) {
            return other.owner->GetDeclNode() != candidate.owner->GetDeclNode() &&
                   IsDerivedFromDeclaration(other.owner, candidate.owner->GetDeclNode());
        });
        if (!shadowed) {
            result.push_back(candidate);
        }
    }
    return result;
}

std::vector<ObjectType const *> CollectSupertypes(ObjectType const *type)
{
    std::vector<ObjectType const *> result;
    std::vector<ObjectType const *> pending;
    std::unordered_set<ObjectType const *> visited {type};
    auto appendEdges = [&pending](ObjectType const *current) {
        for (auto *interface : current->Interfaces()) {
            pending.push_back(interface);
        }
        if (current->SuperType() != nullptr) {
            pending.push_back(current->SuperType());
        }
    };
    appendEdges(type);
    while (!pending.empty()) {
        auto *current = pending.back();
        pending.pop_back();
        if (!visited.insert(current).second) {
            continue;
        }
        result.push_back(current);
        appendEdges(current);
    }
    return result;
}

// Override owners denote declarations, not mutually substitutable open types.
// For B<TB> extends A<TB>, the stored owner of A's member is A<TA>. B<TB>
// is not a source subtype of A<TA>; its base is A<TB>. Comparing open owners
// with the source subtype relation therefore makes override selection depend on
// unrelated binder identities. Walk declaration ancestry here, then check the
// specialized signature's actual parameter/result contracts at the caller.
// This does not erase generic arguments or relax source variance.
bool IsDerivedFromDeclaration(ObjectType const *type, ir::AstNode const *declaration)
{
    if (type->GetDeclNode() == declaration) {
        return true;
    }
    auto supertypes = CollectSupertypes(type);
    return std::any_of(supertypes.begin(), supertypes.end(),
                       [declaration](auto *super) { return super->GetDeclNode() == declaration; });
}

Substitution BuildApplicationSubstitution(ObjectType const *object)
{
    Substitution substitution;
    auto *base = object->GetBaseType();
    if (base == nullptr || base == object) {
        return substitution;
    }
    auto const &parameters = base->TypeArguments();
    auto const &arguments = object->TypeArguments();
    ES2PANDA_ASSERT(parameters.size() == arguments.size());
    for (size_t index = 0; index < parameters.size(); ++index) {
        ES2PANDA_ASSERT(arguments[index]->IsReferenceType());
        substitution.emplace(parameters[index]->AsTypeParameter(), arguments[index]);
    }
    return substitution;
}

void ObjectMemberQuery::ResolveBinding(ObjectType const *object, varbinder::LocalVariable *binding)
{
    if (binding->TsType() != nullptr) {
        return;
    }
    auto *declared = binding->Original();
    auto *node = declared->Declaration()->Node();
    if (binding == declared && !node->IsMethodDefinition() &&
        !(node->IsClassProperty() && checker_->Binder()->CanDeferMembers(declared->GetScope()))) {
        return;
    }
    auto *type = declared->TsType() != nullptr ? declared->TsType() : checker_->GetTypeOfVariable(declared);
    if (binding != declared) {
        auto substitution = BuildApplicationSubstitution(object);
        type = type->Substitute(checker_->Relation(), &substitution);
    }
    binding->SetTsType(type);
}

void ObjectMemberQuery::Specialize(ObjectType const *object, ObjectType const *base)
{
    auto subst = BuildApplicationSubstitution(object);
    auto specialize = [&](varbinder::LocalVariable *prop) {
        auto *copy = checker_->Allocator()->New<varbinder::LocalVariable>(prop);
        if (auto *type = prop->TsType(); type != nullptr) {
            copy->SetTsType(type->Substitute(checker_->Relation(), &subst));
        }
        return copy;
    };
    for (auto kind : {PropertyType::INSTANCE_FIELD, PropertyType::STATIC_FIELD, PropertyType::INSTANCE_METHOD,
                      PropertyType::STATIC_METHOD, PropertyType::INSTANCE_DECL, PropertyType::STATIC_DECL}) {
        for (auto const &[name, prop] : Bindings(base, kind)) {
            Insert(object, kind, specialize(prop), name);
        }
    }
}

static Type *ValidateTypeArguments(Checker *checker, ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                                   const lexer::SourcePosition &pos)
{
    if (!checker->CheckNumberOfTypeArguments(type, typeArgs, pos)) {
        return checker->GlobalTypeError();
    }
    if (type->TypeArguments().empty()) {
        return type;
    }
    return nullptr;
}

template <typename Container>
static Substitution CreateInstantiationSubstitution(Checker *checker, ObjectType *type, Container &typeArgTypes)
{
    auto const &typeParams = type->TypeArguments();

    while (typeArgTypes.size() < typeParams.size()) {
        typeArgTypes.push_back(typeParams.at(typeArgTypes.size()));
    }

    auto substitution = Substitution {};
    for (size_t idx = 0; idx < typeParams.size(); idx++) {
        if (!substitution.empty()) {
            typeArgTypes[idx] = typeArgTypes[idx]->Substitute(checker->Relation(), &substitution);
        }
        if (!typeParams[idx]->IsTypeParameter()) {
            continue;
        }
        checker->EmplaceSubstituted(&substitution, typeParams[idx]->AsTypeParameter(), typeArgTypes[idx]);
    }

    return substitution;
}

static Type *InstantiateWithSubstitution(Checker *checker, ObjectType *type, Substitution &&substitution,
                                         const lexer::SourcePosition &pos)
{
    auto const &typeParams = type->TypeArguments();
    ConstraintCheckScope ctScope(checker);
    auto *result = type->Substitute(checker->Relation(), &substitution)->AsObjectType();
    checker->PendingConstraintCheckRecords().push_back({&typeParams, std::move(substitution), pos});

    ctScope.TryCheckConstraints();
    return result;
}
// CC-OFFNXT(huge_depth[C++]) solid logic
Type *InstantiateType(Checker *checker, ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                      const lexer::SourcePosition &pos)
{
    if (auto *result = ValidateTypeArguments(checker, type, typeArgs, pos); result != nullptr) {
        return result;
    }
    std::vector<Type *> typeArgTypes;
    typeArgTypes.reserve(type->TypeArguments().size());

    if (typeArgs != nullptr) {
        for (auto *const it : typeArgs->Params()) {
            auto *paramType = checker::TypeResolver(checker).Resolve(it);
            ES2PANDA_ASSERT(paramType != nullptr);
            if (paramType->IsTypeError()) {
                return paramType;
            }
            ES2PANDA_ASSERT(!paramType->IsPrimitiveType());
            typeArgTypes.push_back(paramType);
        }
    }

    while (typeArgTypes.size() < type->TypeArguments().size()) {
        Type *defaultType = nullptr;
        if (type->TypeArguments().at(typeArgTypes.size())->IsTypeParameter()) {
            defaultType = type->TypeArguments().at(typeArgTypes.size())->AsTypeParameter()->GetDefaultType();
        } else {
            defaultType = type->TypeArguments().at(typeArgTypes.size());
        }

        if (defaultType != nullptr && !defaultType->IsTypeError()) {
            typeArgTypes.emplace_back(defaultType);
        } else {
            ES2PANDA_ASSERT(checker->IsAnyError());
            typeArgTypes.emplace_back(checker->GlobalObjectType());
        }
    }

    auto substitutionPos =
        (typeArgs == nullptr) ? type->Variable()->Declaration()->Node()->Range().start : typeArgs->Range().start;
    auto *result = InstantiateWithSubstitution(
        checker, type, CreateInstantiationSubstitution(checker, type, typeArgTypes), substitutionPos);
    ES2PANDA_ASSERT(result->IsObjectType());
    return result;
}

Type *InstantiateType(Checker *checker, ObjectType *type, ArenaVector<Type *> &&typeArgs,
                      const lexer::SourcePosition &pos)
{
    if (type->HasObjectFlag(ObjectFlags::ENUM)) {
        return nullptr;
    }
    return InstantiateWithSubstitution(checker, type, CreateInstantiationSubstitution(checker, type, typeArgs), pos);
}

}  // namespace ark::es2panda::checker
