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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/controlFlow.h"
#include "checker/ets/reachability.h"
#include "checker/signatureMatch.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "checker/types/typeFlag.h"
#include "checker/types/typeRelation.h"
#include "compiler/base/memberAccess.h"
#include "compiler/lowering/ets/unboxLowering.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/value.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "generated/tokenType.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/awaitExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literal.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/sequenceExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/visitor/IterateAstVisitor.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"

#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::compiler {

namespace {

static bool AnyOfElementTypes(checker::Type *type, const std::function<bool(checker::Type *)> &isFunc)
{
    auto const anyOf = [&isFunc](ArenaVector<checker::Type *> const &list) {
        auto const pred = [&isFunc](checker::Type *t) { return AnyOfElementTypes(t, isFunc); };
        return std::any_of(list.begin(), list.end(), pred);
    };
    return (type->IsTupleType() && anyOf(type->AsTupleType()->GetTupleTypesList())) ||
           (type->IsArrayType() && isFunc(type->AsArrayType()->ElementType())) ||
           (type->IsUnionType() && anyOf(type->AsUnionType()->ConstituentTypes())) ||
           (type->IsObjectType() && anyOf(type->AsObjectType()->TypeArguments()));
}

static bool IsRecursivelyUnboxed(checker::Type *t)
{
    return t->IsPrimitiveType() || AnyOfElementTypes(t, IsRecursivelyUnboxed);
}

static bool TypeIsBoxedPrimitive(checker::Type const *tp)
{
    return tp != nullptr && tp->IsObjectType() && tp->AsObjectType()->IsBoxedPrimitive();
}

static bool IsIntrinsicConvertiblePrimitive(checker::Type *tp)
{
    using checker::TypeFlag;
    static constexpr TypeFlag CONVERTIBLE_PRIMITIVE =
        TypeFlag::NUMERIC | TypeFlag::CHAR | TypeFlag::BOOLEAN | TypeFlag::VOID;

    return tp->HasTypeFlag(CONVERTIBLE_PRIMITIVE);
}

static bool IsUnboxingApplicable(checker::Type *t)
{
    return TypeIsBoxedPrimitive(t) || AnyOfElementTypes(t, IsUnboxingApplicable);
}


}  // namespace

static checker::Type *NormalizeType(UnboxContext *uctx, checker::Type *t);

static checker::Type *MaybeRecursivelyUnboxType(UnboxContext *uctx, checker::Type *t)
{
    if (TypeIsBoxedPrimitive(t)) {
        return uctx->checker->MaybeUnboxType(t);
    }
    return NormalizeType(uctx, t);
}

static checker::Type *MaybeRecursivelyUnboxTupleType(UnboxContext *uctx, checker::Type *t)
{
    bool anyChange = false;
    auto *srcTup = t->AsTupleType();

    std::vector<checker::Type *> newTps;
    for (auto *e : srcTup->GetTupleTypesList()) {
        auto *newE = NormalizeType(uctx, e);
        newTps.push_back(newE);
        anyChange |= (newE != e);
    }

    return anyChange
               ? uctx->checker->CreateTupleType(std::move(newTps), srcTup->HasTypeFlag(checker::TypeFlag::READONLY))
               : t;
}

static checker::Type *MaybeRecursivelyUnboxUnionType(UnboxContext *uctx, checker::Type *t)
{
    bool anyChange = false;
    auto *srcUnion = t->AsUnionType();
    std::vector<checker::Type *> newTps;
    for (auto *e : srcUnion->ConstituentTypes()) {
        auto *newE = NormalizeType(uctx, e);
        newTps.push_back(newE);
        anyChange |= (newE != e);
    }
    return anyChange ? checker::CreateUnionType(uctx->checker, std::move(newTps)) : t;
}

template <class Type>
static Type *MaybeRecursivelyUnboxObjectType(UnboxContext *uctx, Type *t)
{
    bool anyChange = false;

    auto *objTp = t->AsObjectType();
    ArenaVector<checker::Type *> newTps {uctx->allocator->Adapter()};
    for (auto *e : objTp->TypeArguments()) {
        auto *newE = NormalizeType(uctx, e);
        newTps.push_back(newE);
        anyChange |= (newE != e);
    }
    return anyChange ? objTp->GetOriginalBaseType()->SubstituteArguments(uctx->checker->Relation(), newTps) : t;
}

static checker::Type *NormalizeType(UnboxContext *uctx, checker::Type *t)
{
    if (t == nullptr) {
        return t;
    }

    if (t->IsTypeParameter()) {
        // Semantic bounds are stable declaration facts. Erasure reads them
        // through RuntimeTypeQuery; lowering must not normalize them in place.
        return t;
    }

    if (t->IsTupleType()) {
        return MaybeRecursivelyUnboxTupleType(uctx, t);
    }

    if (t->IsArrayType()) {
        auto *srcArr = t->AsArrayType();
        checker::Type *newE = nullptr;
        if (srcArr->IsValueArray()) {
            newE = MaybeRecursivelyUnboxType(uctx, srcArr->ElementType());
        } else {
            newE = NormalizeType(uctx, srcArr->ElementType());
            if (newE->IsPrimitiveType()) {
                newE = uctx->checker->MaybeBoxType(newE);
            }
        }
        return (newE == srcArr->ElementType())
                   ? t
                   : uctx->checker->CreateArrayType(newE, srcArr->IsValueArray(),
                                                    srcArr->HasTypeFlag(checker::TypeFlag::READONLY));
    }

    if (t->IsResizableArrayType()) {
        auto *srcArr = t->AsResizableArrayType();
        auto *newE = NormalizeType(uctx, srcArr->ElementType());
        return (newE == srcArr->ElementType()) ? t : uctx->checker->CreateResizableArrayType(newE);
    }

    if (t->IsUnionType()) {
        return MaybeRecursivelyUnboxUnionType(uctx, t);
    }

    if (t->IsObjectType()) {
        return MaybeRecursivelyUnboxObjectType(uctx, t);
    }

    return t;
}

static void LowerPrimitiveCall(UnboxContext *ctx, ir::CallExpression *call)
{
    auto *entry = tir::PrimitiveEntry(ctx->checker, call);
    if (entry == nullptr) {
        return;
    }
    auto *member = call->Callee()->AsMemberExpression();
    auto *binding = entry->OwnerVar();
    auto *callee = ctx->allocator->New<ir::Identifier>(binding->Name(), ctx->allocator);
    callee->SetRange(member->Property()->Range());
    callee->SetVariable(binding);
    callee->SetTsType(binding->TsType());
    call->SetCallee(callee);
    call->SetSignature(entry);
    call->Arguments().push_back(member->Object());
    member->Object()->SetParent(call);
}

static ir::AstNode *NormalizeNodeType(UnboxContext *uctx, ir::AstNode *child)
{
    if (child->IsCallExpression()) {
        LowerPrimitiveCall(uctx, child->AsCallExpression());
    }
    if (child->IsExpression() && child->AsExpression()->IsTypeNode()) {
        // Avoid dealing with annotation usages.
        // TypeReferenceParts only appear within TypeReference, the only way to get one is
        // again through AnnotationUsage (since it wasn't replaced by OpaqueTypeNode).
        if (child->Parent()->IsAnnotationUsage() || child->IsTypeReferencePart()) {
            return child;
        }
        auto typeNodeType = checker::TypeResolver(uctx->checker).Resolve(child->AsExpression()->AsTypeNode());
        if (typeNodeType == nullptr || typeNodeType->IsAnyType()) {
            return child;
        }
        auto r = uctx->allocator->New<ir::OpaqueTypeNode>(NormalizeType(uctx, typeNodeType), uctx->allocator);
        r->SetRange(child->Range());
        r->SetParent(child->Parent());
        return r;
    }
    if (child->IsTyped()) {
        child->AsTyped()->SetTsType(NormalizeType(uctx, child->AsTyped()->TsType()));
        if (child->Variable() != nullptr && child->Variable()->TsType() != nullptr) {
            child->Variable()->SetTsType(NormalizeType(uctx, child->Variable()->TsType()));
        }
    }
    return child;
}

static void HandleScriptFunctionHeader(UnboxContext *uctx, ir::ScriptFunction *func)
{
    auto *source = func->Signature();
    if (source == nullptr) {
        return;
    }
    // This builtin is the boxing entry point; its result remains a reference.
    const bool boxingFactory = func->Parent()->Parent()->IsMethodDefinition() &&
        func->Parent()->Parent()->AsMethodDefinition()->Id()->Name() == "valueOf" &&
        util::Helpers::GetContainingObjectType(func)->AsObjectType()->IsBoxedPrimitive() && source->ArgCount() == 1;

    auto *declaration = source;
    if (auto *bridge = func->BridgeDeclaration(); bridge != nullptr) {
        declaration = bridge;
    }
    checker::RuntimeTypeQuery runtime(uctx->checker->Types());
    auto normalizeSlot = [&](checker::Type *type, checker::Type const *original, checker::RuntimeTypeUse use) {
        auto const &slot = runtime.Get(original, use);
        if (type->IsUndefinedType() && slot.kind == checker::RuntimeType::Kind::PRIMITIVE &&
            slot.primitive == checker::TypeFlag::VOID) {
            return static_cast<checker::Type *>(uctx->checker->GlobalVoidType());
        }
        // A bound substitution can turn a compound reference slot into Int.
        // Its declaration's runtime layout, not the resulting source spelling,
        // determines whether that top-level primitive wrapper may be unboxed.
        if (slot.kind != checker::RuntimeType::Kind::PRIMITIVE && TypeIsBoxedPrimitive(type)) {
            return type;
        }
        return IsUnboxingApplicable(type) ? MaybeRecursivelyUnboxType(uctx, type) : type;
    };
    auto *lowered = source->MapTypes(
        [&](checker::Type *type, size_t index) {
            if (boxingFactory || index == source->ArgCount()) {
                return MaybeRecursivelyUnboxType(uctx, type);
            }
            return normalizeSlot(type, declaration->Params()[index]->TsType(),
                                 checker::RuntimeTypeUse::DECLARATION_PARAMETER);
        },
        [&](checker::Type *type) {
            if (boxingFactory) {
                return type;
            }
            return normalizeSlot(type, declaration->ReturnType(), checker::RuntimeTypeUse::DECLARATION_RETURN);
        });
    auto const &entries = uctx->varbinder->GetContext()->entryLayouts;
    size_t leading = 0;
    if (auto it = entries.find(func); it != entries.end()) {
        auto const &slots = it->second->leading;
        auto &params = func->Scope()->ParamScope()->Params();
        params.insert(params.begin(), slots.begin(), slots.end());
        leading = slots.size();
        lowered = it->second->Apply(lowered);
    }
    func->SetSignature(lowered);
    for (size_t index = 0; index < lowered->ArgCount() - leading; ++index) {
        auto *parameter = func->Params()[index]->AsParameterExpression();
        auto *type = lowered->Params()[index + leading]->TsType();
        parameter->SetTsType(type);
        parameter->Ident()->SetTsType(type);
        parameter->Variable()->SetTsType(type);
    }
    if (lowered->RestVar() != nullptr) {
        auto *parameter = func->Params().back()->AsParameterExpression();
        ES2PANDA_ASSERT(parameter->IsRestParameter());
        parameter->Ident()->SetTsType(lowered->RestVar()->TsType());
        parameter->Variable()->SetTsType(lowered->RestVar()->TsType());
    }
    uctx->varbinder->BuildFunctionName(func);
}

static void HandleClassProperty(UnboxContext *uctx, ir::ClassProperty *prop)
{
    checker::Type *propType = prop->TsType();
    if (propType == nullptr) {
        propType = prop->Key()->Variable()->TsType();
    }
    if (propType == nullptr) {
        return;
    }
    // The slot of a late-initialized field must represent undefined even
    // for a numeric field. Its declared value type still governs every use.
    if (prop->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
        propType = checker::CreateUnionType(uctx->checker, {propType, uctx->checker->GlobalUndefinedType()});
    }
    if (IsUnboxingApplicable(propType) && prop->Key()->IsIdentifier()) {
        propType = MaybeRecursivelyUnboxType(uctx, propType);
    }
    prop->SetTsType(propType);
}

static bool LowerLocalSlot(UnboxContext *ctx, varbinder::Variable *slot)
{
    if (!IsUnboxingApplicable(slot->TsType())) {
        return false;
    }
    slot->SetTsType(MaybeRecursivelyUnboxType(ctx, slot->TsType()));
    return true;
}

static void HandleVariableDeclarator(UnboxContext *uctx, ir::VariableDeclarator *vdecl)
{
    auto *slot = vdecl->Id()->Variable();
    if (LowerLocalSlot(uctx, slot)) {
        vdecl->SetTsType(slot->TsType());
        vdecl->Id()->SetTsType(slot->TsType());
    }
}

static void HandleDeclarationNode(UnboxContext *uctx, ir::AstNode *ast)
{
    if (ast->IsMethodDefinition()) {
        ast = ast->AsMethodDefinition()->Function();
    }
    if (!uctx->handled.insert(ast).second) {
        return;
    }
    if (ast->IsScriptFunction()) {
        HandleScriptFunctionHeader(uctx, ast->AsScriptFunction());
    } else if (ast->IsClassProperty()) {
        auto *property = ast->AsClassProperty();
        // An override initializes its inherited slot, possibly in an imported class.
        if (auto *base = property->BasePropertyVar(); base != nullptr) {
            HandleDeclarationNode(uctx, base->Declaration()->Node());
        }
        HandleClassProperty(uctx, property);
    } else if (ast->IsVariableDeclarator()) {
        HandleVariableDeclarator(uctx, ast->AsVariableDeclarator());
    }
}

static std::string_view GetUnboxerMethodName(const checker::Type *unboxedType)
{
    if (unboxedType->IsBooleanType()) {
        return Signatures::BOOLEAN_CAST;
    }
    if (unboxedType->IsByteType()) {
        return Signatures::BYTE_CAST;
    }
    // NOTE(pronaip): #29054 Remove IsCharType once stdlib stops using legacy JS type
    if (unboxedType->IsBoxedCharType() || unboxedType->IsCharType()) {
        return Signatures::CHAR_CAST;
    }
    if (unboxedType->IsDoubleType()) {
        return Signatures::DOUBLE_CAST;
    }
    if (unboxedType->IsFloatType()) {
        return Signatures::FLOAT_CAST;
    }
    if (unboxedType->IsIntType()) {
        return Signatures::INT_CAST;
    }
    if (unboxedType->IsLongType()) {
        return Signatures::LONG_CAST;
    }
    if (unboxedType->IsShortType()) {
        return Signatures::SHORT_CAST;
    }
    ES2PANDA_UNREACHABLE();
}

// Primitive adapters name a unique physical implementation. Declaration groups
// retain their source signatures; the lowered prototype belongs to the function.
static checker::Signature const *PrimitiveImplementation(
    UnboxContext *uctx, Span<checker::Signature const *const> declarations,
    std::initializer_list<checker::Type const *> parameters, checker::Type const *resultType = nullptr)
{
    checker::Signature const *selected = nullptr;
    for (auto *source : declarations) {
        if (source->ArgCount() != parameters.size() || source->HasRestParameter()) {
            continue;
        }
        auto *function = source->Function();
        HandleDeclarationNode(uctx, function);
        auto *prototype = function->Signature();
        bool const same =
            (resultType == nullptr || uctx->checker->Relation()->IsIdenticalTo(prototype->ReturnType(), resultType)) &&
            std::equal(prototype->Params().begin(), prototype->Params().end(), parameters.begin(),
                       [uctx](auto *actual, auto *expected) {
                           return uctx->checker->Relation()->IsIdenticalTo(actual->TsType(), expected);
                       });
        if (same) {
            ES2PANDA_ASSERT(selected == nullptr);
            selected = prototype;
        }
    }
    ES2PANDA_ASSERT(selected != nullptr);
    return selected;
}

static checker::Signature const *BoxConstructor(UnboxContext *ctx, checker::Type const *primitive)
{
    auto *box = ctx->checker->MaybeBoxType(primitive)->AsObjectType();
    auto const &constructors = box->ConstructSignatures(ctx->checker);
    return PrimitiveImplementation(ctx, Span<checker::Signature const *const>(constructors), {primitive});
}

static std::pair<varbinder::LocalVariable *, checker::Signature const *> UnboxMethod(
    UnboxContext *ctx, checker::Type const *primitive)
{
    auto *box = ctx->checker->MaybeBoxType(primitive)->AsObjectType();
    auto *method = box->GetOwnProperty(ctx->checker, checker::PropertyType::INSTANCE_METHOD,
                                       GetUnboxerMethodName(primitive));
    ES2PANDA_ASSERT(method != nullptr);
    auto const &methods = method->TsType()->AsMethodType()->CallSignatures();
    return {method, PrimitiveImplementation(ctx, Span<checker::Signature const *const>(methods), {}, primitive)};
}

static std::pair<varbinder::LocalVariable *, checker::Signature const *> PrimitiveConversion(UnboxContext *ctx,
                                                                                             checker::Type const *from,
                                                                                             checker::Type const *to)
{
    auto *box = ctx->checker->MaybeBoxType(from)->AsObjectType();
    auto *method = box->GetOwnProperty(ctx->checker, checker::PropertyType::STATIC_METHOD, GetUnboxerMethodName(to));
    ES2PANDA_ASSERT(method != nullptr);
    auto const &methods = method->TsType()->AsMethodType()->CallSignatures();
    return {method, PrimitiveImplementation(ctx, Span<checker::Signature const *const>(methods), {from}, to)};
}

static ir::Expression *InsertUnboxing(UnboxContext *uctx, ir::Expression *expr)
{
    auto *boxedType = const_cast<checker::Type *>(uctx->checker->Relation()->GetConversionBound(expr->TsType()));
    ES2PANDA_ASSERT(boxedType != nullptr);
    auto *unboxedType = MaybeRecursivelyUnboxType(uctx, boxedType);
    auto *parent = expr->Parent();

    auto *allocator = uctx->allocator;

    // Avoid unboxing application right on top of boxing.
    if (expr->IsNewClassInstanceExpression() && expr->AsNewClassInstanceExpression()->GetArguments().size() == 1 &&
        uctx->checker->Relation()->IsIdenticalTo(expr->AsNewClassInstanceExpression()->GetArguments()[0]->TsType(),
                                                 unboxedType)) {
        auto *ret = expr->AsNewClassInstanceExpression()->GetArguments()[0];
        ret->SetParent(parent);
        return ret;
    }

    auto [methodVar, method] = UnboxMethod(uctx, unboxedType);
    auto *methodId = allocator->New<ir::Identifier>(methodVar->Name(), allocator);
    auto *mexpr = util::NodeAllocator::ForceSetParent<ir::MemberExpression>(
        allocator, expr, methodId, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    auto *call = util::NodeAllocator::ForceSetParent<ir::CallExpression>(
        allocator, mexpr, ArenaVector<ir::Expression *>(allocator->Adapter()), nullptr, false);
    call->SetParent(parent);

    call->SetRange(expr->Range());

    methodId->SetVariable(methodVar);

    mexpr->SetTsType(methodVar->TsType());
    mexpr->SetReceiverType(boxedType->AsObjectType());
    call->SetTsType(unboxedType);
    call->SetSignature(method);
    return call;
}

static ir::Expression *CreateToIntrinsicCallExpression(UnboxContext *uctx, checker::Type *toType,
                                                       checker::Type *exprType, ir::Expression *expr)
{
    auto *allocator = uctx->allocator;
    ES2PANDA_ASSERT(IsIntrinsicConvertiblePrimitive(exprType));

    auto *parent = expr->Parent();
    auto *boxedExprType = uctx->checker->MaybeBoxType(exprType)->AsObjectType();
    auto args = ArenaVector<ir::Expression *>(allocator->Adapter());
    auto name = GetUnboxerMethodName(toType);

    auto *memberExpr = util::NodeAllocator::ForceSetParent<ir::MemberExpression>(
        allocator, allocator->New<ir::OpaqueTypeNode>(boxedExprType, allocator),
        allocator->New<ir::Identifier>(name, allocator), ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    args.push_back(expr);

    auto *call =
        util::NodeAllocator::ForceSetParent<ir::CallExpression>(allocator, memberExpr, std::move(args), nullptr, false);
    call->SetParent(parent);

    call->SetRange(expr->Range());

    auto [methodVar, signature] = PrimitiveConversion(uctx, exprType, toType);
    memberExpr->Property()->SetVariable(methodVar);

    memberExpr->SetTsType(methodVar->TsType());
    memberExpr->SetReceiverType(boxedExprType);
    call->SetTsType(toType);
    call->SetSignature(signature);
    return call;
}

static bool CheckIfOnTopOfUnboxing(UnboxContext *uctx, ir::Expression *expr, checker::Type *boxedType)
{
    constexpr std::array<std::string_view, 8> UNBOXER_METHOD_NAMES {
        Signatures::BOOLEAN_CAST, Signatures::BYTE_CAST, Signatures::CHAR_CAST, Signatures::DOUBLE_CAST,
        Signatures::FLOAT_CAST,   Signatures::INT_CAST,  Signatures::LONG_CAST, Signatures::SHORT_CAST,
    };
    if (expr->IsCallExpression() && expr->AsCallExpression()->Arguments().empty() &&
        expr->AsCallExpression()->Callee()->IsMemberExpression() &&
        expr->AsCallExpression()->Callee()->AsMemberExpression()->Property()->IsIdentifier()) {
        const util::StringView &name =
            expr->AsCallExpression()->Callee()->AsMemberExpression()->Property()->AsIdentifier()->Name();
        return UNBOXER_METHOD_NAMES.cend() != std::find_if(UNBOXER_METHOD_NAMES.cbegin(), UNBOXER_METHOD_NAMES.cend(),
                                                           [&name](const auto &hay) { return name.Is(hay); }) &&
               uctx->checker->Relation()->IsIdenticalTo(
                   expr->AsCallExpression()->Callee()->AsMemberExpression()->Object()->TsType(), boxedType);
    }
    return false;
}

static ir::Expression *LinkUnboxingExpr(ir::Expression *expr, ir::AstNode *parent)
{
    auto *ret = expr->AsCallExpression()->Callee()->AsMemberExpression()->Object();
    ret->SetParent(parent);
    return ret;
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP, G.FUD.05) solid logic
static ir::Expression *InsertBoxing(UnboxContext *uctx, ir::Expression *expr)
{
    auto *unboxedType = expr->TsType();
    auto *boxedType = uctx->checker->MaybeBoxType(unboxedType);
    auto *parent = expr->Parent();

    // Avoid boxing application right on top of unboxing.
    if (CheckIfOnTopOfUnboxing(uctx, expr, boxedType)) {
        return LinkUnboxingExpr(expr, parent);
    }

    auto *allocator = uctx->allocator;

    auto args = ArenaVector<ir::Expression *>(allocator->Adapter());

    args.push_back(expr);
    auto *constrCall = util::NodeAllocator::ForceSetParent<ir::NewClassInstanceExpression>(
        allocator, allocator->New<ir::OpaqueTypeNode>(boxedType, allocator), std::move(args));
    constrCall->SetParent(parent);
    constrCall->SetRange(expr->Range());

    constrCall->SetTsType(boxedType);
    constrCall->SetSignature(BoxConstructor(uctx, unboxedType));
    return constrCall;
}

static checker::Type *SelectTypeToConvert(std::tuple<UnboxContext *, checker::TypeRelation *, checker::Checker *> ctx,
                                          checker::Type *toConvert, checker::Type *expectedType,
                                          checker::Type *actualType)
{
    auto [uctx, relation, checker] = ctx;
    if (toConvert == nullptr && actualType->IsCharType() &&
        relation->IsSubtypeOf(checker->GlobalBuiltinStringType(), expectedType)) {
        return uctx->checker->GlobalBuiltinStringType();
    }
    if (toConvert == nullptr && actualType->IsByteType() &&
        relation->IsSubtypeOf(checker->GlobalCharBuiltinType(), expectedType)) {
        return uctx->checker->GlobalCharBuiltinType();
    }

    // Appears in "~b" if "b" is of type Float
    if (toConvert == nullptr && actualType->IsFloatType() &&
        relation->IsSubtypeOf(checker->GlobalIntBuiltinType(), expectedType)) {
        return checker->GlobalIntBuiltinType();
    }

    // Appears in "~b" if "b" is of type Double
    if (toConvert == nullptr && actualType->IsDoubleType() &&
        relation->IsSubtypeOf(checker->GlobalLongBuiltinType(), expectedType)) {
        return checker->GlobalLongBuiltinType();
    }
    return toConvert;
}

static checker::Type *DetermineTypeToConvert(UnboxContext *uctx, checker::Type *actualType, checker::Type *expectedType)
{
    auto *checker = uctx->checker;
    checker::Type *toConvert = nullptr;
    auto checkSubtyping = [expectedType, checker, &toConvert](checker::Type *tp) {
        if (toConvert != nullptr) {
            return;
        }
        if (checker->Relation()->IsSubtypeOf(checker->MaybeBoxType(tp), expectedType)) {
            toConvert = tp;
        }
    };

    switch (checker->TypeKind(MaybeRecursivelyUnboxType(uctx, actualType))) {
        case checker::TypeFlag::BYTE:
            checkSubtyping(checker->GlobalByteBuiltinType());
            [[fallthrough]];
        case checker::TypeFlag::SHORT:
            checkSubtyping(checker->GlobalShortBuiltinType());
            [[fallthrough]];
        case checker::TypeFlag::CHAR:
        case checker::TypeFlag::INT:
            checkSubtyping(checker->GlobalIntBuiltinType());
            [[fallthrough]];
        case checker::TypeFlag::LONG:
            checkSubtyping(checker->GlobalLongBuiltinType());
            [[fallthrough]];
        case checker::TypeFlag::FLOAT:
            checkSubtyping(checker->GlobalFloatBuiltinType());
            [[fallthrough]];
        case checker::TypeFlag::DOUBLE:
            checkSubtyping(checker->GlobalDoubleBuiltinType());
            [[fallthrough]];
        default:
            break;
    }

    toConvert =
        SelectTypeToConvert(std::make_tuple(uctx, checker->Relation(), checker), toConvert, expectedType, actualType);
    return toConvert;
}

/* NOTE(gogabr): conversions should be inserted at the checker stage. This function is temporary. */
// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP, huge_cyclomatic_complexity) solid logic
static ir::Expression *InsertPrimitiveConversionIfNeeded(UnboxContext *uctx, ir::Expression *expr,
                                                         checker::Type *expectedType)
{
    auto *checker = uctx->checker;
    auto *relation = checker->Relation();
    auto *actualType = expr->TsType();

    ES2PANDA_ASSERT(IsRecursivelyUnboxed(actualType));

    if (relation->IsSubtypeOf(uctx->checker->MaybeBoxType(actualType), expectedType)) {
        return expr;
    }
    if (!IsIntrinsicConvertiblePrimitive(actualType)) {
        return expr;
    }

    auto *toConvert = DetermineTypeToConvert(uctx, actualType, expectedType);
    if (toConvert == nullptr) {
        // No valid primitive conversion path for this reference expectation.
        // Keep the primitive value as-is and let caller perform plain boxing.
        return expr;
    }
    auto *toConvertUnboxed = checker->MaybeUnboxType(toConvert);

    return CreateToIntrinsicCallExpression(uctx, toConvertUnboxed, actualType, expr);
}

// CC-OFFNXT(huge_cyclomatic_complexity, huge_cca_cyclomatic_complexity[C++], G.FUN.01-CPP) solid logic
static ir::Expression *PerformLiteralConversion(UnboxContext *uctx, lexer::Number const &n, checker::Type *expectedType)
{
    auto *allocator = uctx->allocator;
    bool isInt = false;
    int64_t longValue = 0;
    double doubleValue = 0.0;
    if (n.IsByte()) {
        longValue = n.GetByte();
        isInt = true;
    } else if (n.IsShort()) {
        longValue = n.GetShort();
        isInt = true;
    } else if (n.IsInt()) {
        longValue = n.GetInt();
        isInt = true;
    } else if (n.IsLong()) {
        longValue = n.GetLong();
        isInt = true;
    } else if (n.IsFloat()) {
        doubleValue = n.GetFloat();
        isInt = false;
    } else if (n.IsDouble()) {
        doubleValue = n.GetDouble();
        isInt = false;
    } else {
        ES2PANDA_UNREACHABLE();
    }

    lexer::Number num {};
    if (expectedType->IsByteType()) {
        num = lexer::Number {isInt ? (int8_t)longValue : (int8_t)doubleValue};
    } else if (expectedType->IsShortType()) {
        num = lexer::Number {isInt ? (int16_t)longValue : (int16_t)doubleValue};
    } else if (expectedType->IsIntType()) {
        num = lexer::Number {isInt ? (int32_t)longValue : (int32_t)doubleValue};
    } else if (expectedType->IsLongType()) {
        num = lexer::Number {isInt ? longValue : (int64_t)doubleValue};
    } else if (expectedType->IsFloatType()) {
        num = lexer::Number {isInt ? (float)longValue : (float)doubleValue};
    } else if (expectedType->IsDoubleType()) {
        num = lexer::Number {isInt ? (double)longValue : doubleValue};
    } else {
        ES2PANDA_UNREACHABLE();
    }

    auto *res = allocator->New<ir::NumberLiteral>(num);
    res->SetTsType(expectedType);
    return res;
}

static ir::Expression *InsertConversionBetweenPrimitivesIfNeeded(UnboxContext *uctx, ir::Expression *expr,
                                                                 checker::Type *expectedType)
{
    auto *oldType = expr->TsType();
    if (uctx->checker->Relation()->IsIdenticalTo(oldType, expectedType)) {
        return expr;
    }
    if (!IsIntrinsicConvertiblePrimitive(oldType)) {
        return expr;
    }

    auto *parent = expr->Parent();
    ir::Expression *res;

    auto range = expr->Range();

    if (expr->IsNumberLiteral() && expectedType->HasTypeFlag(checker::TypeFlag::NUMERIC)) {
        /* Some contexts (namely, annotations) expect literals, so provide them if possible */
        res = PerformLiteralConversion(uctx, expr->AsNumberLiteral()->Number(), expectedType);
        res->SetRange(range);
    } else if (expr->IsCharLiteral() && expectedType->HasTypeFlag(checker::TypeFlag::NUMERIC)) {
        res = PerformLiteralConversion(uctx, lexer::Number {static_cast<int32_t>(expr->AsCharLiteral()->Char())},
                                       expectedType);
        res->SetRange(range);
    } else {
        res = CreateToIntrinsicCallExpression(uctx, expectedType, oldType, expr);
    }

    res->SetParent(parent);
    res->SetTsType(expectedType);
    return res;
}

static ir::Expression *InsertReferenceCastIfNeeded(UnboxContext *uctx, ir::Expression *expr,
                                                   checker::Type *expectedType)
{
    if (uctx->checker->Relation()->IsSubtypeOf(expr->TsType(), expectedType)) {
        return expr;
    }

    auto *allocator = uctx->allocator;
    auto *parent = expr->Parent();
    auto range = expr->Range();
    auto *asExpr = util::NodeAllocator::ForceSetParent<ir::TSAsExpression>(
        allocator, expr, allocator->New<ir::OpaqueTypeNode>(expectedType, allocator), false);
    asExpr->SetParent(parent);
    asExpr->SetTsType(expectedType);
    asExpr->TypeAnnotation()->SetTsType(expectedType);
    asExpr->TypeAnnotation()->SetRange(range);
    asExpr->SetRange(range);
    return asExpr;
}

static ir::Expression *AdjustType(UnboxContext *uctx, ir::Expression *expr, checker::Type *expectedType)
{
    if (expr == nullptr) {
        return nullptr;
    }

    ES2PANDA_ASSERT(expectedType != nullptr);
    expectedType = uctx->checker->GetNormalizedType(expectedType);
    // Admission compares completed union normal forms. Use the same source
    // view to select value conversion; the original expression and its generic
    // declaration slot still retain their own types and required runtime guards.
    auto *actualType = uctx->checker->GetNormalizedType(expr->TsType());
    auto *boxedSource = uctx->checker->Relation()->GetConversionBound(actualType);

    if (actualType->IsVoidType()) {
        return expr;
    }
    if (ir::IsInAnnotation(expr) && actualType->IsPrimitiveType() && TypeIsBoxedPrimitive(expectedType)) {
        checker::Type *primitiveType = uctx->checker->MaybeUnboxType(expectedType);
        return InsertConversionBetweenPrimitivesIfNeeded(uctx, expr, primitiveType);
    }
    if (actualType->IsPrimitiveType() && checker::Checker::IsReferenceType(expectedType)) {
        expr = InsertPrimitiveConversionIfNeeded(uctx, expr, expectedType);
        return InsertReferenceCastIfNeeded(uctx, InsertBoxing(uctx, expr), expectedType);
    }
    if (TypeIsBoxedPrimitive(boxedSource) && expectedType->IsPrimitiveType()) {
        return InsertConversionBetweenPrimitivesIfNeeded(uctx, InsertUnboxing(uctx, expr), expectedType);
    }
    if (TypeIsBoxedPrimitive(boxedSource) && checker::Checker::IsReferenceType(expectedType) &&
        !uctx->checker->Relation()->IsSubtypeOf(actualType, expectedType)) {
        return AdjustType(uctx, InsertUnboxing(uctx, expr), expectedType);
    }
    if (actualType->IsPrimitiveType() && expectedType->IsPrimitiveType()) {
        return InsertConversionBetweenPrimitivesIfNeeded(uctx, expr, expectedType);
    }
    return expr;
}

static ir::Expression *AdjustCallArgument(UnboxContext *uctx, checker::Signature const *callSig,
                                          ir::Expression *argument, size_t index)
{
    auto const &slots = callSig->Function()->Signature()->Params();
    if (index >= slots.size()) {
        if (callSig->HasRestParameter() && !argument->IsSpreadElement()) {
            return AdjustType(uctx, argument, checker::GetCallParameterType(uctx->checker, callSig, index, false));
        }
        return argument;
    }
    auto *slot = slots[index]->TsType();
    return AdjustType(uctx, argument, slot->IsPrimitiveType() ? slot : callSig->Params()[index]->TsType());
}

static void AdjustCallArgsForCallee(UnboxContext *uctx, checker::Signature const *callSig,
                                    ArenaVector<ir::Expression *> &arguments)
{
    for (size_t i = 0; i < arguments.size(); ++i) {
        arguments[i] = AdjustCallArgument(uctx, callSig, arguments[i], i);
    }
}

static checker::Signature const *LowerCallSignature(UnboxContext *uctx, checker::Signature const *source,
                                                    ir::ScriptFunction *function)
{
    auto *declaration = function->Signature();
    auto const &resultSlot = checker::RuntimeTypeQuery(uctx->checker->Types())
                                 .Get(declaration->ReturnType(), checker::RuntimeTypeUse::RETURN);
    return source->MapTypes(
        [&](checker::Type *type, size_t index) {
            return index < declaration->ArgCount() && declaration->Params()[index]->TsType()->IsPrimitiveType()
                       ? declaration->Params()[index]->TsType() : type;
        },
        [&](checker::Type *type) {
            // Recursive checking can borrow a wider source result before an
            // overriding finalizer proves that the declaration never returns.
            // The call still uses the completed declaration's novalue slot and
            // must terminate before a consumer attempts to read an accumulator.
            // Source subtyping of the final result alone cannot preserve an ABI.
            return declaration->ReturnType()->IsPrimitiveType() ||
                           resultSlot.kind == checker::RuntimeType::Kind::NON_RETURNING
                       ? declaration->ReturnType()
                       : NormalizeType(uctx, type);
        });
}

// A checked reference cast and a change of storage are distinct. For example,
// a parameter entering through an erased slot must pass the Int check before
// the primitive implementation can read its payload.
static tir::Value const *ConvertValue(UnboxContext *ctx, tir::Value const *input, checker::Type const *type)
{
    auto *source = input->Type();
    auto *relation = ctx->checker->Relation();
    if (source->IsNeverType() || type->IsVoidType() || source == type) {
        return input;
    }

    auto *origin = input->origin;
    auto cast = [&](tir::Value const *value, checker::Type const *target) {
        return ctx->allocator->New<tir::Value>(tir::Value {origin, tir::Cast {value, target}});
    };
    if (source->IsVoidType()) {
        return cast(input, type);
    }

    using Kind = tir::CallSite::Kind;
    auto invoke = [&](Kind kind, checker::Signature const *method, checker::Type const *result) {
        ArenaVector<tir::Value const *> args(ctx->allocator->Adapter());
        args.push_back(input);
        tir::Call call {{kind, origin, result, method}, std::move(args)};
        return ctx->allocator->New<tir::Value>(tir::Value {origin, std::move(call)});
    };
    if (source->IsPrimitiveType() && type->IsPrimitiveType()) {
        if (relation->IsIdenticalTo(source, type)) {
            return input;
        }
        return invoke(Kind::STATIC, PrimitiveConversion(ctx, source, type).second, type);
    }
    if (source->IsPrimitiveType()) {
        ES2PANDA_ASSERT(type->IsReferenceType());
        auto *box = ctx->checker->MaybeBoxType(source)->AsObjectType();
        input = invoke(Kind::CONSTRUCT, BoxConstructor(ctx, source), box);
    } else if (type->IsPrimitiveType()) {
        auto *box = ctx->checker->MaybeBoxType(type)->AsObjectType();
        if (!relation->IsRuntimeSubtypeOf(source, box)) {
            input = cast(input, box);
        }
        return invoke(Kind::VIRTUAL, UnboxMethod(ctx, type).second, type);
    }
    return relation->IsRuntimeSubtypeOf(input->Type(), type) ? input : cast(input, type);
}

// Flow refinement changes the type observed on a read, never the register
// holding the local. The runtime type query projects nested array elements.
template <typename Type>
static Type *LowerReadType(UnboxContext *ctx, Type *checked, checker::Type *slot)
{
    return slot->IsPrimitiveType() ? slot : ctx->checker->MaybeBoxType(checked);
}

static tir::Value const *LowerValue(UnboxContext *ctx, tir::Value const *value);
static void LowerBlock(UnboxContext *ctx, tir::Block &block, checker::Type const *resultType);

static tir::Condition LowerCondition(UnboxContext *ctx, tir::Condition condition)
{
    if (auto *logical = std::get_if<tir::Condition::Logical>(&condition.operation)) {
        logical->left = ctx->allocator->New<tir::Condition>(LowerCondition(ctx, *logical->left));
        logical->right = ctx->allocator->New<tir::Condition>(LowerCondition(ctx, *logical->right));
        return condition;
    }
    if (auto *comparison = std::get_if<tir::Comparison>(&condition.operation)) {
        if (comparison->type->IsReferenceType() && !tir::Comparison::IsOrdered(comparison->op)) {
            // Reference equality accepts any two references. Each argument
            // keeps its own runtime type, including a projected callable.
            comparison->type = ctx->checker->GlobalAnyType();
        }
        auto lower = [&](tir::Value const *input) {
            auto *value = LowerValue(ctx, input);
            return comparison->type->IsReferenceType() ? ConvertValue(ctx, value, comparison->type) : value;
        };
        comparison->left = lower(comparison->left);
        comparison->right = lower(comparison->right);
        return condition;
    }
    auto &predicate = std::get<tir::Condition::Predicate>(condition.operation);
    auto *operand = LowerValue(ctx, predicate.operand);
    auto *type = operand->Type();
    if (predicate.kind == tir::Condition::Kind::IS_NOT_NULLISH || type->IsVoidType()) {
        type = ctx->checker->MaybeBoxType(type);
    } else if (ctx->checker->MaybeUnboxType(type)->IsBooleanType()) {
        type = ctx->checker->GlobalBooleanType();
    }
    predicate.operand = ConvertValue(ctx, operand, type);
    return condition;
}

static tir::Field LowerField(UnboxContext *ctx, tir::Field const &field)
{
    auto *slot = const_cast<ir::ClassProperty *>(tir::FieldStorage(field.variable));
    HandleDeclarationNode(ctx, slot);
    if (field.receiver == nullptr) {
        return {nullptr, field.variable, slot->TsType()};
    }
    auto *receiver = LowerValue(ctx, field.receiver);
    receiver = ConvertValue(ctx, receiver, util::Helpers::GetContainingObjectType(slot));
    auto *type =
        LowerReadType(ctx, field.type != nullptr ? field.type : slot->Id()->Variable()->TsType(), slot->TsType());
    return {receiver, field.variable, type};
}

static tir::Value const *LowerFieldRead(UnboxContext *ctx, ir::AstNode const *origin, tir::Field const &field)
{
    auto read = LowerField(ctx, field);
    auto *slot = tir::FieldStorage(field.variable);
    auto *type = slot->TsType();
    auto *relation = ctx->checker->Relation();
    if (relation->IsSubtypeOf(type, ctx->checker->GlobalNeverType())) {
        auto *trap = ctx->allocator->New<tir::Value>(tir::Value {origin, tir::Trap {ctx->checker->GlobalNeverType()}});
        if (read.receiver == nullptr) {
            return trap;
        }
        tir::Sequence sequence {ctx->allocator};
        sequence.code.statements.emplace_back(tir::Evaluate {read.receiver});
        sequence.result = trap;
        return ctx->allocator->New<tir::Value>(tir::Value {origin, std::move(sequence)});
    }

    auto *parent = origin->Parent();
    // LEGACY a selector used inside another selector defers its undefined
    // check to the consuming operation. Keep the existing exception order.
    bool const checkedByUse =
        parent != nullptr && (parent->IsMemberExpression() ||
                              (parent->IsCallExpression() && parent->AsCallExpression()->Callee() == origin));
    if (type->IsReferenceType()) {
        if (read.receiver == nullptr && !checkedByUse && relation->IsDisjointFromUndefined(type)) {
            read.readCheck = tir::Field::ReadCheck::STATIC_INITIALIZATION;
        } else if (slot->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
            read.readCheck = tir::Field::ReadCheck::DEFINITE_ASSIGNMENT;
        }
    }
    return ctx->allocator->New<tir::Value>(tir::Value {origin, read});
}

static tir::Value const *LowerArrayAccess(UnboxContext *ctx, ir::AstNode const *origin, tir::ArrayAccess access)
{
    auto *receiver = LowerValue(ctx, access.receiver);
    if (receiver->Type()->IsNeverType()) {
        return receiver;
    }
    access.receiver = ConvertValue(ctx, receiver, access.arrayType);
    if (auto *read = std::get_if<tir::ArrayAccess::Element>(&access.operation)) {
        read->index = LowerValue(ctx, read->index);
        access.type = read->index->Type()->IsNeverType() ? ctx->checker->GlobalNeverType()
                                                         : tir::ArrayElementType(ctx->checker, access.arrayType);
    } else if (auto *store = std::get_if<tir::ArrayAccess::Store>(&access.operation)) {
        store->index = LowerValue(ctx, store->index);
        auto *element = tir::ArrayElementType(ctx->checker, access.arrayType);
        store->value = ConvertValue(ctx, LowerValue(ctx, store->value), element);
        access.type = store->index->Type()->IsNeverType() ? ctx->checker->GlobalNeverType() : store->value->Type();
    } else {
        access.type = ctx->checker->GlobalIntType();
    }
    return ctx->allocator->New<tir::Value>(tir::Value {origin, access});
}

static tir::CallSite LowerCallSite(UnboxContext *ctx, tir::CallSite site)
{
    auto *function = site.target->Function();
    bool const refined = !ctx->checker->Relation()->IsIdenticalTo(site.result, site.target->ReturnType());
    HandleDeclarationNode(ctx, function);
    site.target = LowerCallSignature(ctx, site.target, function);
    if (site.kind == tir::CallSite::Kind::CONSTRUCT) {
        site.result = MaybeRecursivelyUnboxObjectType(ctx, site.result);
    } else {
        // A checked use of a captured local can be narrower than the cell's
        // get or set result. Guard that use from the physical declaration.
        auto *result = site.target->ReturnType();
        if (refined && result->IsReferenceType()) {
            // The invoke still returns a reference. A primitive consumer
            // unboxes its checked carrier as a separate typed operation.
            result = ctx->checker->MaybeBoxType(const_cast<checker::Type *>(site.result));
        }
        site.result = result;
        site.unchecked = ctx->checker->GuaranteedTypeForUncheckedCast(function->Signature()->ReturnType(), result);
    }
    return site;
}

static tir::Value const *LowerArrayCopy(UnboxContext *ctx, ir::AstNode const *origin, tir::ArrayCopy copy)
{
    copy.input = LowerValue(ctx, copy.input);
    if (copy.input->Type()->IsNeverType()) {
        return copy.input;
    }
    if (copy.calls) {
        copy.calls->length = LowerCallSite(ctx, copy.calls->length);
        copy.calls->element = LowerCallSite(ctx, copy.calls->element);
    }
    auto *element = copy.calls ? copy.calls->element.result : tir::ArrayElementType(ctx->checker, copy.input->Type());
    copy.element->SetTsType(const_cast<checker::Type *>(element));
    auto *result = tir::ArrayElementType(ctx->checker, copy.type);
    copy.converted = ConvertValue(ctx, LowerValue(ctx, copy.converted), result);
    return ctx->allocator->New<tir::Value>(tir::Value {origin, copy});
}

static tir::Value const *LowerStorageDefault(UnboxContext *ctx, ir::AstNode const *origin, checker::Type const *slot)
{
    auto *checker = ctx->checker;
    auto *relation = checker->Relation();
    if (slot->IsReferenceType()) {
        auto *undefined = checker->GlobalUndefinedType();
        if (relation->IsSubtypeOf(undefined, slot)) {
            return ctx->allocator->New<tir::Value>(tir::Value {origin, tir::Constant {undefined, std::monostate {}}});
        }
        auto *null = checker->GlobalNullType();
        if (relation->IsIdenticalTo(null, slot)) {
            return ctx->allocator->New<tir::Value>(tir::Value {origin, tir::Constant {null, std::monostate {}}});
        }
        if (slot->IsObjectType() && slot->AsObjectType()->IsBoxedPrimitive()) {
            auto const &constructors = slot->AsObjectType()->ConstructSignatures(checker);
            auto const ctor = std::find_if(constructors.begin(), constructors.end(), [](auto *signature) {
                return signature->ArgCount() == 0U && !signature->HasRestParameter();
            });
            if (ctor != constructors.end()) {
                tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, origin, slot, *ctor};
                return ctx->allocator->New<tir::Value>(
                    tir::Value {origin, tir::Call {LowerCallSite(ctx, site),
                                                   ArenaVector<tir::Value const *>(ctx->allocator->Adapter())}});
            }
        }
        return ctx->allocator->New<tir::Value>(tir::Value {origin, tir::UninitializedReference {slot}});
    }

    tir::Constant zero {slot, int64_t {0}};
    if (slot->IsBooleanType()) {
        zero.data = false;
    } else if (slot->IsCharType()) {
        zero.data = char16_t {0};
    } else if (slot->IsDoubleType() || slot->IsFloatType()) {
        zero.data = 0.0;
    }
    return ctx->allocator->New<tir::Value>(tir::Value {origin, zero});
}

static void LowerEvaluation(UnboxContext *ctx, tir::Evaluate &statement)
{
    if (auto *local = std::get_if<varbinder::LocalVariable *>(&statement.destination)) {
        auto *slot = *local;
        LowerLocalSlot(ctx, slot);
        if (std::holds_alternative<tir::DefaultValue>(statement.value->operation)) {
            statement.value = LowerStorageDefault(ctx, statement.value->origin, slot->TsType());
        } else {
            statement.value = ConvertValue(ctx, LowerValue(ctx, statement.value), slot->TsType());
        }
        return;
    }
    statement.value = LowerValue(ctx, statement.value);
    if (auto *field = std::get_if<tir::Field>(&statement.destination)) {
        *field = LowerField(ctx, *field);
        auto *slot = tir::FieldStorage(field->variable);
        statement.value = ConvertValue(ctx, statement.value, field->type);
        statement.value = ConvertValue(ctx, statement.value, slot->TsType());
    }
}

static tir::Value const *LowerValue(UnboxContext *ctx, tir::Value const *value)
{
    if (auto *sequence = std::get_if<tir::Sequence>(&value->operation)) {
        auto result = *sequence;
        LowerBlock(ctx, result.code, nullptr);
        result.result = LowerValue(ctx, result.result);
        return ctx->allocator->New<tir::Value>(tir::Value {value->origin, std::move(result)});
    }
    if (auto *read = std::get_if<tir::LocalRead>(&value->operation)) {
        if (read->refinement == nullptr) {
            return value;
        }
        auto *slot = read->variable->TsType();
        auto *type = LowerReadType(ctx, read->refinement, slot);
        // A source refinement need not narrow the erased carrier. For example,
        // a non-null T stored in Object can still erase to Any. Load the actual
        // register type and check the refinement separately in that case.
        if (slot->IsReferenceType() && !ctx->checker->Relation()->IsRuntimeSubtypeOf(type, slot)) {
            auto *load = ctx->allocator->New<tir::Value>(tir::Value {value->origin, tir::LocalRead {read->variable}});
            return ctx->allocator->New<tir::Value>(tir::Value {value->origin, tir::Cast {load, type}});
        }
        if (type == read->refinement) {
            return value;
        }
        return ctx->allocator->New<tir::Value>(tir::Value {value->origin, tir::LocalRead {read->variable, type}});
    }
    if (auto *write = std::get_if<tir::LocalWrite>(&value->operation)) {
        auto *input = ConvertValue(ctx, LowerValue(ctx, write->value), write->variable->TsType());
        tir::LocalWrite result {write->variable, input, write->postfix};
        return ctx->allocator->New<tir::Value>(tir::Value {value->origin, result});
    }
    if (auto *field = std::get_if<tir::Field>(&value->operation)) {
        return LowerFieldRead(ctx, value->origin, *field);
    }
    if (auto *array = std::get_if<tir::ArrayAllocation>(&value->operation)) {
        auto *length = LowerValue(ctx, array->length);
        auto *element = array->type->IsResizableArrayType() ? ctx->checker->GlobalAnyType()
                                                            : tir::ArrayElementType(ctx->checker, array->type);
        auto *fill = array->fill == nullptr ? nullptr : ConvertValue(ctx, LowerValue(ctx, array->fill), element);
        return ctx->allocator->New<tir::Value>(
            tir::Value {value->origin, tir::ArrayAllocation {array->type, length, fill, array->kind}});
    }
    if (auto *literal = std::get_if<tir::ArrayLiteral>(&value->operation)) {
        auto *element = tir::ArrayElementType(ctx->checker, literal->type);
        ArenaVector<tir::Value const *> inputs(ctx->allocator->Adapter());
        inputs.reserve(literal->elements.size());
        for (auto *input : literal->elements) {
            inputs.push_back(ConvertValue(ctx, LowerValue(ctx, input), element));
        }
        return ctx->allocator->New<tir::Value>(
            tir::Value {value->origin, tir::ArrayLiteral {literal->type, std::move(inputs)}});
    }
    if (auto *array = std::get_if<tir::ArrayAccess>(&value->operation)) {
        return LowerArrayAccess(ctx, value->origin, *array);
    }
    if (auto *copy = std::get_if<tir::ArrayCopy>(&value->operation)) {
        return LowerArrayCopy(ctx, value->origin, *copy);
    }
    auto lowerOperand = [&](auto operation, auto *storage, auto *result) -> tir::Value const * {
        auto *input = LowerValue(ctx, operation.operand);
        if (input->Type()->IsNeverType()) {
            return input;
        }
        operation.operand = storage == nullptr ? input : ConvertValue(ctx, input, storage);
        operation.type = result;
        return ctx->allocator->New<tir::Value>(tir::Value {value->origin, operation});
    };
    if (auto *unary = std::get_if<tir::Unary>(&value->operation)) {
        return lowerOperand(*unary, unary->type, unary->type);
    }
    if (auto *conversion = std::get_if<tir::BigIntToDouble>(&value->operation)) {
        return lowerOperand(*conversion, ctx->checker->GlobalBigIntType(), conversion->type);
    }
    if (auto *await = std::get_if<tir::Await>(&value->operation)) {
        return lowerOperand(*await, ctx->checker->GlobalAnyType(), await->type);
    }
    if (auto *test = std::get_if<tir::InstanceOf>(&value->operation)) {
        auto *boolean = ctx->checker->GlobalBooleanType();
        return lowerOperand(*test, ctx->checker->GlobalAnyType(), boolean);
    }
    if (auto *text = std::get_if<tir::StringConversion>(&value->operation)) {
        auto *storage = text->parameter->IsAnyType() ? nullptr : text->parameter;
        return lowerOperand(*text, storage, text->type);
    }
    if (auto *tag = std::get_if<tir::TypeOf>(&value->operation)) {
        auto *storage = tag->operand->Type()->IsVoidType() ? ctx->checker->GlobalUndefinedType() : nullptr;
        return lowerOperand(*tag, storage, tag->type);
    }
    if (auto *binary = std::get_if<tir::Arithmetic>(&value->operation)) {
        auto *type = ctx->checker->MaybeUnboxType(binary->type);
        auto *left = ConvertValue(ctx, LowerValue(ctx, binary->left), type);
        auto *right = ConvertValue(ctx, LowerValue(ctx, binary->right), type);
        tir::Arithmetic result {binary->op, left, right, type};
        return ctx->allocator->New<tir::Value>(tir::Value {value->origin, result});
    }
    if (std::holds_alternative<tir::Trap>(value->operation)) {
        return value;
    }
    if (auto *constant = std::get_if<tir::Constant>(&value->operation)) {
        auto *type = ctx->checker->MaybeUnboxType(constant->type);
        if (type == constant->type) {
            return value;
        }
        return ctx->allocator->New<tir::Value>(tir::Value {value->origin, tir::Constant {type, constant->data}});
    }
    if (auto *text = std::get_if<tir::StringConcat>(&value->operation)) {
        auto parts = text->parts;
        auto *type = text->type;
        for (auto *&part : parts) {
            part = LowerValue(ctx, part);
            if (part->Type()->IsNeverType()) {
                type = part->Type();
            }
        }
        return ctx->allocator->New<tir::Value>(
            tir::Value {value->origin, tir::StringConcat {std::move(parts), type, text->operation}});
    }
    if (auto *check = std::get_if<tir::NonNull>(&value->operation)) {
        auto *operand = LowerValue(ctx, check->operand);
        if (operand->Type()->IsNeverType()) {
            return operand;
        }
        return ctx->allocator->New<tir::Value>(tir::Value {value->origin, tir::NonNull {operand, check->type}});
    }
    if (auto *cast = std::get_if<tir::Cast>(&value->operation)) {
        auto *operand = LowerValue(ctx, cast->operand);
        if (cast->mode == tir::Cast::Mode::SOURCE_ASSERTION && operand->Type()->IsPrimitiveType() &&
            !operand->Type()->IsVoidType()) {
            operand = ConvertValue(ctx, operand, ctx->checker->MaybeBoxType(operand->Type()));
        }
        // A source cast can check undefined or function arity even when
        // both sides erase to the same VM class.
        if (operand->Type()->IsReferenceType() && cast->type->IsReferenceType()) {
            return ctx->allocator->New<tir::Value>(
                tir::Value {value->origin, tir::Cast {operand, cast->type, cast->mode}});
        }
        return ConvertValue(ctx, operand, cast->type);
    }

    if (auto *conditional = std::get_if<tir::Conditional>(&value->operation)) {
        auto condition = LowerCondition(ctx, conditional->condition);
        if (auto *predicate = std::get_if<tir::Condition::Predicate>(&condition.operation);
            predicate != nullptr && predicate->operand->Type()->IsNeverType()) {
            return predicate->operand;
        }
        auto *consequent = LowerValue(ctx, conditional->consequent);
        auto *alternate = LowerValue(ctx, conditional->alternate);
        auto *result = consequent->Type()->IsNeverType() && alternate->Type()->IsNeverType()
                           ? ctx->checker->GlobalNeverType()
                           : ctx->checker->MaybeUnboxType(conditional->type);
        consequent = ConvertValue(ctx, consequent, result);
        alternate = ConvertValue(ctx, alternate, result);
        if (condition.NeverCompletes()) {
            result = ctx->checker->GlobalNeverType();
        }
        return ctx->allocator->New<tir::Value>(
            tir::Value {value->origin, tir::Conditional {condition, consequent, alternate, result}});
    }

    auto const &call = std::get<tir::Call>(value->operation);
    auto site = LowerCallSite(ctx, call.site);
    size_t const offset = site.HasReceiver() ? 1U : 0U;
    ES2PANDA_ASSERT(call.inputs.size() >= offset && call.inputs.size() <= site.ParameterCount() + offset);
    ArenaVector<tir::Value const *> inputs(ctx->allocator->Adapter());
    inputs.reserve(call.inputs.size());
    if (site.HasReceiver()) {
        auto *receiver = LowerValue(ctx, call.inputs.front());
        inputs.push_back(ConvertValue(ctx, receiver, site.target->Owner()));
    }
    for (size_t i = offset; i < call.inputs.size(); ++i) {
        auto [type, storage] = site.ParameterAt(i - offset);
        auto *input = LowerValue(ctx, call.inputs[i]);
        auto *argument = ConvertValue(ctx, input, type);
        inputs.push_back(ConvertValue(ctx, argument, storage));
    }
    if (site.assignmentType != nullptr) {
        site.assignmentType = site.result->IsNeverType() ? nullptr : inputs.back()->Type();
    }
    return ctx->allocator->New<tir::Value>(tir::Value {value->origin, tir::Call {site, std::move(inputs)}});
}

static void ReplaceInParent(ir::AstNode *from, ir::AstNode *to)
{
    // clang-format off
    // CC-OFFNXT(G.FMT.14-CPP) project code style
    auto const replaceNode = [=](ir::AstNode *child) -> ir::AstNode* {
        if (child == from) {
            to->SetParent(from->Parent());
            return to;
        }
        return child;
    };
    // clang-format on
    from->Parent()->TransformChildren(replaceNode);
}

namespace {
struct UnboxVisitor final : public ir::visitor::EmptyAstVisitor {
    UnboxVisitor(UnboxContext *uctx, public_lib::Context *context) : uctx_(uctx), context_(context) {}

    inline checker::Type *GetArrayElementType(checker::Type *arrType)
    {
        return uctx_->checker->GetElementTypeOfArray(arrType);
    }

    void VisitReturnStatement(ir::ReturnStatement *retStmt) override
    {
        if (retStmt->Argument() == nullptr || context_->unreachableStatements.count(retStmt) != 0) {
            return;
        }
        auto const *nearestScriptFunction = util::Helpers::GetContainingFunction(retStmt);
        ES2PANDA_ASSERT(nearestScriptFunction != nullptr && retStmt->ReturnType() != nullptr);
        // Each return owns its checked operand contract. A pending completion
        // need not escape its function: `try { return 2.5; } finally { return
        // "ok"; }` infers String, but evaluating its first return still produces
        // Double. Converting that operand to String would insert a throwing
        // cast before the finalizer and could enter an otherwise untaken catch.
        // Diagnostic-only returns likewise have no obligation to produce the
        // function's result. Do not manufacture a conversion to that result.
        auto *type = retStmt->ReturnType();
        if (!uctx_->checker->Relation()->IsIdenticalTo(type, nearestScriptFunction->Signature()->ReturnType())) {
            type = MaybeRecursivelyUnboxType(uctx_, type);
        }
        // An already matching slot can intentionally remain boxed, notably a
        // generic bridge result and the primitive boxing entry point.
        retStmt->SetReturnType(type);
        retStmt->SetArgument(AdjustType(uctx_, retStmt->Argument(), type));
    }

    void VisitIfStatement(ir::IfStatement *ifStmt) override
    {
        if (TypeIsBoxedPrimitive(ifStmt->Test()->TsType())) {
            ifStmt->SetTest(InsertUnboxing(uctx_, ifStmt->Test()));
        }
    }

    void VisitWhileStatement(ir::WhileStatement *whStmt) override
    {
        if (TypeIsBoxedPrimitive(whStmt->Test()->TsType())) {
            whStmt->SetTest(InsertUnboxing(uctx_, whStmt->Test()));
        }
    }

    void VisitSwitchStatement(ir::SwitchStatement *swtch) override
    {
        auto *discType = uctx_->checker->MaybeUnboxType(swtch->Discriminant()->TsType());
        if (discType->IsStringType()) {
            return;
        }
        swtch->SetDiscriminant(AdjustType(uctx_, swtch->Discriminant(), discType));
        for (auto *scase : swtch->Cases()) {
            scase->SetTest(AdjustType(uctx_, scase->Test(), discType));
        }
    }

    void VisitCallExpression(ir::CallExpression *call) override
    {
        if (call->Signature() == nullptr) {
            uctx_->checker->LogError(diagnostic::IMPROPER_NESTING_INTERFACE, {}, call->Start());
            return;
        }
        auto *arrow = call->ArrowView();
        if (arrow == nullptr && call->Callee()->TsType() != nullptr && call->Callee()->TsType()->IsArrowType()) {
            // LEGACY manually bound calls lack the checked view. Recover the
            // protocol only for an unambiguous arrow-valued callee.
            arrow = call->Callee()->TsType()->AsArrowType();
            call->SetArrowView(arrow);
        }
        if (arrow != nullptr) {
            auto *source = arrow->ArrowSignature();
            // Source parameter conversion precedes erasure to the invoke slot.
            auto &args = call->Arguments();
            for (size_t i = 0; i < args.size(); ++i) {
                if (!args[i]->IsSpreadElement()) {
                    auto *type = checker::GetCallParameterType(uctx_->checker, source, i, false);
                    args[i] = AdjustType(uctx_, args[i], uctx_->checker->MaybeBoxType(type));
                }
            }
            return;
        }
        if (!call->Signature()->HasFunction()) {
            for (auto *&arg : call->Arguments()) {
                arg = AdjustType(uctx_, arg, uctx_->checker->MaybeBoxType(arg->TsType()));
            }
            return;
        }

        auto *source = tir::ProjectSourceCall(context_, call);
        if (source == nullptr) {
            uctx_->checker->LogError(diagnostic::POSTCOND_FAILED, {"projected source call"}, call->Start());
            return;
        }
        auto *func = source->Function();
        HandleDeclarationNode(uctx_, func);
        call->SetSignature(LowerCallSignature(uctx_, source, func));
        AdjustCallArgsForCallee(uctx_, call->Signature(), call->Arguments());

        if (call->Signature()->HasSignatureFlag(checker::SignatureFlags::THIS_RETURN_TYPE)) {
            // Checking already bound the receiver, including super calls. The
            // lowering context is not a second authority for that result type.
            call->SetTsType(call->Signature()->ReturnType());
        } else if (auto *returnType = call->Signature()->ReturnType(); returnType->IsPrimitiveType()) {
            call->SetTsType(returnType);
        }
    }

    void VisitObjectExpression(ir::ObjectExpression *expr) override
    {
        auto *signature = expr->ConstructorSignature();
        if (signature == nullptr) {
            return;
        }
        auto *constructor = signature->Function();
        HandleDeclarationNode(uctx_, constructor);
        expr->SetConstructorSignature(LowerCallSignature(uctx_, signature, constructor));
        for (auto *element : expr->Properties()) {
            auto *property = element->AsProperty();
            auto const &target = property->InitTarget();
            checker::Type *type;
            if (auto *entry = std::get_if<ir::Property::EntryInitializer>(&target)) {
                auto *function = entry->method->Function();
                HandleDeclarationNode(uctx_, function);
                auto *method = LowerCallSignature(uctx_, entry->method, function);
                property->SetInitTarget(ir::Property::EntryInitializer {method});
                property->SetKey(AdjustCallArgument(uctx_, method, property->Key(), 0));
                property->SetValue(AdjustCallArgument(uctx_, method, property->Value(), 1));
                continue;
            }
            if (auto *index = std::get_if<size_t>(&target)) {
                type = expr->ConstructorSignature()->Params()[*index]->TsType();
            } else if (auto *setter = std::get_if<checker::Signature const *>(&target)) {
                auto *function = (*setter)->Function();
                HandleDeclarationNode(uctx_, function);
                auto *applied = LowerCallSignature(uctx_, *setter, function);
                property->SetInitTarget(applied);
                type = applied->Params().front()->TsType();
            } else {
                auto *field = std::get<varbinder::LocalVariable *>(target);
                ES2PANDA_ASSERT(field != nullptr && field->Declaration()->Node()->IsClassProperty());
                auto *decl = field->Declaration()->Node()->AsClassProperty();
                HandleDeclarationNode(uctx_, decl);
                type = decl->TsType()->IsPrimitiveType() ? decl->TsType() : field->TsType();
            }
            property->SetValue(AdjustType(uctx_, property->Value(), type));
        }
    }

    void VisitNewClassInstanceExpression(ir::NewClassInstanceExpression *call) override
    {
        if (call->TsType()->IsArrayType()) {
            auto &args = call->GetArguments();
            args[0] = AdjustType(uctx_, args[0], uctx_->checker->GlobalIntType());
            if (args.size() == 2U) {
                args[1] = AdjustType(uctx_, args[1], call->TsType()->AsArrayType()->ElementType());
            }
            return;
        }
        if (call->Signature() == nullptr) {
            uctx_->checker->LogError(diagnostic::NO_MATCHING_SIG_2, {"constructor"}, call->Start());
            return;
        }
        auto *func = call->Signature()->Function();
        HandleDeclarationNode(uctx_, func);
        call->SetSignature(LowerCallSignature(uctx_, call->Signature(), func));
        // String(Any) stringifies its operand directly. Passing it through
        // an erased parameter would allocate a box just to read it back.
        if (!call->TsType()->IsStringType() || call->Signature()->ArgCount() != 1 ||
            !call->Signature()->Params().front()->TsType()->IsAnyType()) {
            AdjustCallArgsForCallee(uctx_, call->Signature(), call->GetArguments());
        }

        // The typed body already carries the source arrow view. The lowered
        // constructor expression denotes the class instance.
        call->SetTsType(call->GetTypeRef()->TsType());
    }

    void VisitIntrinsicNode(ir::IntrinsicNode *intrin) override
    {
        for (size_t i = 0; i < intrin->Arguments().size(); i++) {
            auto arg = intrin->Arguments()[i];
            // Type operands describe an intrinsic operation; they are not
            // runtime values and must never be boxed or converted to Any.
            if (arg->IsTypeNode()) {
                continue;
            }
            auto expectedType = intrin->ExpectedTypeAt(uctx_->checker, i);
            expectedType = expectedType == nullptr ? uctx_->checker->GlobalAnyType() : expectedType;
            intrin->Arguments()[i] = AdjustType(uctx_, arg, expectedType);
        }
    }

    void VisitSpreadElement(ir::SpreadElement *spread) override
    {
        spread->SetTsType(spread->Argument()->TsType());
    }

    void VisitArrayExpression(ir::ArrayExpression *aexpr) override
    {
        auto *unboxedType = MaybeRecursivelyUnboxType(uctx_, aexpr->TsType());
        aexpr->SetTsType(unboxedType);

        for (size_t i = 0; i < aexpr->Elements().size(); i++) {
            checker::Type *expectedType;
            if (aexpr->TsType()->IsTupleType()) {
                expectedType = aexpr->TsType()->AsTupleType()->GetTypeAtIndex(i);
            } else if (aexpr->TsType()->IsArrayType() || aexpr->TsType()->IsResizableArrayType()) {
                expectedType = GetArrayElementType(aexpr->TsType());
            } else {
                ES2PANDA_UNREACHABLE();
            }
            aexpr->Elements()[i] = AdjustType(uctx_, aexpr->Elements()[i], expectedType);
        }
    }

    void HandleArithmeticLike(ir::BinaryExpression *bexpr)
    {
        bexpr->SetTsType(uctx_->checker->MaybeUnboxType(bexpr->TsType()));
        bexpr->SetOperationType(uctx_->checker->MaybeUnboxType(bexpr->OperationType()));
        if (TypeIsBoxedPrimitive(uctx_->checker->Relation()->GetConversionBound(bexpr->Left()->TsType()))) {
            bexpr->SetLeft(InsertUnboxing(uctx_, bexpr->Left()));
        }
        if (TypeIsBoxedPrimitive(uctx_->checker->Relation()->GetConversionBound(bexpr->Right()->TsType()))) {
            bexpr->SetRight(InsertUnboxing(uctx_, bexpr->Right()));
        }
    }

    void HandleComparison(ir::BinaryExpression *binary)
    {
        auto *operation = binary->OperationType();
        bool const bigIntOrdering = binary->IsOrderedComparison() && operation->IsBigIntType();
        auto convert = [this, operation, bigIntOrdering](ir::Expression *operand) {
            auto *checker = uctx_->checker;
            auto *type = operand->TsType();
            if (bigIntOrdering && !type->IsBigIntType()) {
                // The checker already admitted this operand as numeric. Use
                // the same unboxing and erased-carrier checks as other comparisons.
                auto *primitive =
                    checker->CheckIfFloatingPoint(type) ? checker->GlobalDoubleType() : checker->GlobalLongType();
                return AdjustType(uctx_, operand, primitive);
            }
            if (operation->IsReferenceType()) {
                return AdjustType(uctx_, operand, uctx_->checker->MaybeBoxType(type));
            }
            if (operation->IsDoubleType() &&
                uctx_->checker->MaybeUnboxInRelation(type) == uctx_->checker->GlobalLongType()) {
                return AdjustType(uctx_, operand, uctx_->checker->GlobalLongType());
            }
            return AdjustType(uctx_, operand, operation);
        };
        binary->SetLeft(convert(binary->Left()));
        binary->SetRight(convert(binary->Right()));
        binary->SetTsType(uctx_->checker->GlobalBooleanType());
    }

    void HandleLogical(ir::BinaryExpression *bexpr)
    {
        auto *oldLeft = bexpr->Left();
        auto *oldRight = bexpr->Right();
        // The checker owns the source result join. Recomputing it from literal
        // syntax here changed values and could even turn 0.5 into a falsy Long 0
        // before short-circuit evaluation. Only choose its representation here.
        auto *leftType = oldLeft->TsType();
        auto *rightType = oldRight->TsType();
        auto *resultType = uctx_->checker->MaybeBoxType(bexpr->TsType());
        if (leftType->IsPrimitiveType() && uctx_->checker->Relation()->IsIdenticalTo(leftType, rightType) &&
            uctx_->checker->Relation()->IsIdenticalTo(uctx_->checker->MaybeBoxType(leftType), resultType)) {
            resultType = leftType;
        } else {
            // Test each operand in its own representation. Narrowing the left to
            // a statically selected right result before its truth test is wrong.
            bexpr->SetLeft(AdjustType(uctx_, oldLeft, uctx_->checker->MaybeBoxType(leftType)));
            bexpr->SetRight(AdjustType(uctx_, oldRight, uctx_->checker->MaybeBoxType(rightType)));
        }
        if (bexpr->Result() == oldLeft) {
            bexpr->SetResult(bexpr->Left());
        } else if (bexpr->Result() == oldRight) {
            bexpr->SetResult(bexpr->Right());
        }
        bexpr->SetTsType(resultType);
        bexpr->SetOperationType(resultType);
    }

    void VisitAwaitExpression(ir::AwaitExpression *expr) override
    {
        expr->TransformChildren([this](ir::AstNode *argument) {
            return AdjustType(uctx_, argument->AsExpression(), uctx_->checker->GlobalAnyType());
        });
    }

    void VisitBinaryExpression(ir::BinaryExpression *bexpr) override
    {
        if (bexpr->IsEquality() || bexpr->IsOrderedComparison()) {
            HandleComparison(bexpr);
            return;
        }
        if (bexpr->IsArithmetic() ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_LEFT_SHIFT ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_RIGHT_SHIFT ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT) {
            HandleArithmeticLike(bexpr);
            return;
        }
        if (bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
            bexpr->SetLeft(
                AdjustType(uctx_, bexpr->Left(),
                           checker::CreateUnionType(uctx_->checker, {bexpr->TsType(), uctx_->checker->GlobalNullType(),
                                                                     uctx_->checker->GlobalUndefinedType()})));
            bexpr->SetRight(AdjustType(uctx_, bexpr->Right(), bexpr->TsType()));
            return;
        }
        if (bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
            HandleLogical(bexpr);
            return;
        }

        if (bexpr->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF) {
            bexpr->SetLeft(AdjustType(uctx_, bexpr->Left(), uctx_->checker->MaybeBoxType(bexpr->Left()->TsType())));
            bexpr->SetTsType(uctx_->checker->GlobalBooleanType());
            return;
        }
    }

    void VisitUnaryExpression(ir::UnaryExpression *uexpr) override
    {
        if (uexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_TILDE) {
            uexpr->SetArgument(AdjustType(uctx_, uexpr->Argument(), uexpr->TsType()));
        }

        uexpr->SetTsType(uctx_->checker->MaybeUnboxType(uexpr->TsType()));
        if (TypeIsBoxedPrimitive(uctx_->checker->Relation()->GetConversionBound(uexpr->Argument()->TsType()))) {
            uexpr->SetArgument(InsertUnboxing(uctx_, uexpr->Argument()));
        }
    }

    static bool IsStaticMemberExpression(ir::MemberExpression *mexpr)
    {
        ES2PANDA_ASSERT(mexpr->Kind() == ir::MemberExpressionKind::PROPERTY_ACCESS);

        return checker::Checker::IsVariableStatic(mexpr->PropVar());
    }

    checker::Type *GetHandledGetterSetterType(ir::Expression *expr, checker::Type *propType)
    {
        if (!propType->IsMethodType()) {
            if (expr->IsMemberExpression() && expr->AsMemberExpression()->Property()->Variable() != nullptr) {
                expr->AsMemberExpression()->Property()->Variable()->SetTsType(propType);
            }
            return propType;
        }
        auto *accessors = expr->IsMemberExpression() ? expr->AsMemberExpression()->Accessors()
                                                   : expr->AsIdentifier()->Accessors();
        ES2PANDA_ASSERT(accessors != nullptr);
        bool writes = expr->Parent()->IsAssignmentExpression() &&
                      expr->Parent()->AsAssignmentExpression()->Left() == expr;
        return GetHandledAccessorType(accessors, writes);
    }

    checker::Type *GetHandledAccessorType(checker::AccessorResolution const *accessors, bool writes)
    {
        auto *signature = writes ? accessors->Setter() : accessors->Getter();
        ES2PANDA_ASSERT(signature != nullptr && !signature->IsExtensionAccessor());
        HandleDeclarationNode(uctx_, signature->Function());
        auto *current = signature->Function()->Signature();
        auto *slot = writes ? current->Params()[0]->TsType() : current->ReturnType();
        auto *semantic = writes ? signature->Params()[0]->TsType() : signature->ReturnType();
        return slot->IsPrimitiveType() ? slot : semantic;
    }

    bool HandleDeclarationIfNeeded(ir::MemberExpression *mexpr, varbinder::Variable *var)
    {
        if (var->Declaration() != nullptr && var->Declaration()->Node() != nullptr &&
            var->Declaration()->Node()->IsTyped() && mexpr->Object()->TsType() != nullptr &&
            !mexpr->Object()->TsType()->IsAnyType()) {
            HandleDeclarationNode(uctx_, var->Declaration()->Node());
            return true;
        }
        return false;
    }

    void SetUnboxedPropType(ir::MemberExpression *mexpr, checker::Type *propType)
    {
        /* Special handling for getters/setters. */
        if (propType->IsMethodType()) {
            // Method groups are declaration metadata; only accessor uses produce a value here.
            if (!propType->AsMethodType()->IsAccessor()) {
                return;
            }
            propType = GetHandledGetterSetterType(mexpr, propType);
        }
        if (IsRecursivelyUnboxed(propType)) {
            mexpr->Property()->SetTsType(propType);
            mexpr->SetTsType(propType);
        }
    }

    bool LowerMemberCall(ir::MemberExpression *member)
    {
        auto *accessors = member->Accessors();
        if (accessors == nullptr) {
            return false;
        }
        auto *parent = member->Parent();
        bool writes = parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == member;
        auto *signature = writes ? accessors->Setter() : accessors->Getter();
        if (signature == nullptr || (!signature->IsExtensionAccessor() && !member->IsComputed())) {
            return false;
        }

        auto *function = signature->Function();
        HandleDeclarationNode(uctx_, function);
        if (!writes && signature->ReturnType() != member->TsType()) {
            signature = signature->WithReturnType(member->TsType());
        }
        auto *target = LowerCallSignature(uctx_, signature, function);
        auto *first = target->Params().front()->TsType();
        if (member->IsComputed()) {
            member->SetProperty(AdjustType(uctx_, member->Property(), first));
        } else {
            member->SetObject(AdjustType(uctx_, member->Object(), first));
        }
        if (writes) {
            member->SetTsType(target->Params()[1]->TsType());
        } else {
            member->SetAccessors(uctx_->allocator->New<checker::AccessorResolution>(target, accessors->Setter()));
            member->SetTsType(target->ReturnType());
        }
        return true;
    }

    // CC-OFFNXT(C_RULE_ID_FUNCTION_NESTING_LEVEL, huge_method[C++], huge_cca_cyclomatic_complexity[C++]) solid logic
    // CC-OFFNXT(huge_cyclomatic_complexity, huge_depth[C++], huge_depth, huge_method, G.FUN.01-CPP, G.FUN.05) solid
    void VisitMemberExpression(ir::MemberExpression *mexpr) override
    {
        // The checked operation view transforms with the source. In particular,
        // ValueArray element slots must use the lowered primitive element kind.
        if (auto *receiver = mexpr->ReceiverType(); receiver != nullptr) {
            mexpr->SetReceiverType(NormalizeType(uctx_, receiver));
        }
        auto *receiver = mexpr->ReceiverType();
        if (receiver == nullptr) {
            // LEGACY manually bound lowering/plugin nodes can omit the view.
            // Ordinary checked members always record it before lowering.
            receiver = uctx_->checker->GetMemberLookupType(mexpr->Object()->TsType());
            mexpr->SetReceiverType(receiver);
        }
        if (LowerMemberCall(mexpr)) {
            return;
        }
        if (auto *field = GetTupleField(uctx_->checker, mexpr); field != nullptr) {
            HandleDeclarationNode(uctx_, field->Declaration()->Node());
            // The tuple key is a checked integer literal. Selecting its field
            // has no effect of its own. Preserve the receiver and use the same
            // bound property operation for reads and assignments.
            auto *key = context_->AllocNode<ir::Identifier>(field->Name(), uctx_->allocator);
            key->SetRange(mexpr->Property()->Range());
            key->SetVariable(field);
            key->SetTsType(field->TsType());
            auto *access = util::NodeAllocator::ForceSetParent<ir::MemberExpression>(
                uctx_->allocator, mexpr->Object(), key, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
            access->SetRange(key->Range());
            access->SetReceiverType(receiver->AsTupleType()->GetWrapperType());
            access->SetTsType(NormalizeType(uctx_, mexpr->TsType()));
            ReplaceInParent(mexpr, access);
            return;
        }
        if (mexpr->Kind() == ir::MemberExpressionKind::PROPERTY_ACCESS ||
            /* Workaround for memo plugin */
            mexpr->Kind() == ir::MemberExpressionKind::NONE || mexpr->Kind() == ir::MemberExpressionKind::GETTER ||
            mexpr->Kind() == ir::MemberExpressionKind::SETTER) {
            if (auto propVar = mexpr->Property()->Variable(); propVar != nullptr) {
                checker::Type *propType = nullptr;
                if (HandleDeclarationIfNeeded(mexpr, propVar)) {
                    propType = propVar->Declaration()->Node()->AsTyped()->TsType();
                } else if (propVar->TsType() != nullptr) {
                    propType = propVar->TsType();
                } else {
                    propType = mexpr->Property()->TsType();
                }
                ES2PANDA_ASSERT(propType != nullptr);
                SetUnboxedPropType(mexpr, propType);
            } else if (propVar == nullptr && receiver->IsArrayType() &&
                       mexpr->Property()->AsIdentifier()->Name() == "length") {
                mexpr->SetTsType(uctx_->checker->GlobalIntType());
            }
            if (mexpr->Object()->TsType() != nullptr && mexpr->Object()->TsType()->IsPrimitiveType() &&
                !IsStaticMemberExpression(mexpr)) {
                // NOTE(gogabr): need to handle some elementary method calls as intrinsics
                mexpr->SetObject(InsertBoxing(uctx_, mexpr->Object()));
            }
        } else if (mexpr->Kind() == ir::MemberExpressionKind::ELEMENT_ACCESS) {
            // Array indexing consumes a primitive index.
            if (TypeIsBoxedPrimitive(mexpr->Property()->TsType())) {
                mexpr->SetProperty(InsertUnboxing(uctx_, mexpr->Property()));
            }

            if (receiver->IsArrayType()) {
                mexpr->SetTsType(GetArrayElementType(receiver));
            }
            /* mexpr->Object() may also have never type; nothing needs to be done in that case */
        } else {
            ES2PANDA_UNREACHABLE();
        }
    }

    void VisitTSAsExpression(ir::TSAsExpression *asExpr) override
    {
        auto *exprType = asExpr->Expr()->TsType();
        auto *targetType = asExpr->TypeAnnotation()->TsType();
        if (targetType->IsPrimitiveType() || TypeIsBoxedPrimitive(targetType)) {
            if (exprType->IsPrimitiveType() || TypeIsBoxedPrimitive(exprType)) {
                auto *primTargetType = MaybeRecursivelyUnboxType(uctx_, targetType);
                auto *primExprType = MaybeRecursivelyUnboxType(uctx_, exprType);
                const bool isBooleanPrimitiveCast = primTargetType->IsPrimitiveType() &&
                                                    primExprType->IsPrimitiveType() && !primTargetType->IsVoidType() &&
                                                    !primExprType->IsVoidType() &&
                                                    (primTargetType->IsBooleanType() != primExprType->IsBooleanType());
                if (isBooleanPrimitiveCast || primExprType->IsVoidType()) {
                    // These assertions require a reference check. In particular,
                    // void must be evaluated and materialized as undefined, never
                    // treated as a primitive boolean/number accumulator value.
                    auto *boxedExprType = uctx_->checker->MaybeBoxType(exprType);
                    auto *boxedTargetType = uctx_->checker->MaybeBoxType(targetType);
                    asExpr->SetExpr(AdjustType(uctx_, asExpr->Expr(), boxedExprType));
                    asExpr->TypeAnnotation()->SetTsType(boxedTargetType);
                    asExpr->SetTsType(boxedTargetType);
                } else {
                    asExpr->TypeAnnotation()->SetTsType(primTargetType);
                    asExpr->SetExpr(AdjustType(uctx_, asExpr->Expr(), primExprType));
                    asExpr->SetTsType(primTargetType);
                }
            } else {
                auto *boxedTargetType = uctx_->checker->MaybeBoxType(targetType);
                asExpr->TypeAnnotation()->SetTsType(boxedTargetType);
                asExpr->SetTsType(boxedTargetType);
            }
        } else if (exprType->IsPrimitiveType()) {
            asExpr->SetExpr(AdjustType(uctx_, asExpr->Expr(), targetType));
        }
        asExpr->SetTsType(asExpr->TypeAnnotation()->TsType());
    }

    void VisitConditionalExpression(ir::ConditionalExpression *cexpr) override
    {
        if (TypeIsBoxedPrimitive(cexpr->Test()->TsType())) {
            cexpr->SetTest(InsertUnboxing(uctx_, cexpr->Test()));
        }

        auto *tp = cexpr->TsType();
        if (!tp->IsPrimitiveType() && !TypeIsBoxedPrimitive(tp)) {
            // Box if needed
            cexpr->SetConsequent(AdjustType(uctx_, cexpr->Consequent(), tp));
            cexpr->SetAlternate(AdjustType(uctx_, cexpr->Alternate(), tp));
        } else {
            // Unbox if needed
            auto *primTp = uctx_->checker->MaybeUnboxType(tp);
            cexpr->SetConsequent(AdjustType(uctx_, cexpr->Consequent(), primTp));
            cexpr->SetAlternate(AdjustType(uctx_, cexpr->Alternate(), primTp));
            cexpr->SetTsType(primTp);
        }
    }

    void VisitBlockExpression(ir::BlockExpression *bexpr) override
    {
        auto &stmts = bexpr->Statements();
        auto *lastStmt = stmts[stmts.size() - 1];
        ES2PANDA_ASSERT(lastStmt->IsExpressionStatement());

        bexpr->SetTsType(lastStmt->AsExpressionStatement()->GetExpression()->TsType());
    }

    void VisitSequenceExpression(ir::SequenceExpression *sexpr) override
    {
        sexpr->SetTsType(sexpr->Sequence().back()->TsType());
    }

    void HandleLiteral(ir::Literal *lit)
    {
        if (lit->TsType() == nullptr) {
            return;
        }
        lit->SetTsType(uctx_->checker->MaybeUnboxType(lit->TsType()));
    }

    void VisitBooleanLiteral(ir::BooleanLiteral *blit) override
    {
        HandleLiteral(blit);
    }
    void VisitCharLiteral(ir::CharLiteral *clit) override
    {
        HandleLiteral(clit);
    }
    void VisitNumberLiteral(ir::NumberLiteral *nlit) override
    {
        HandleLiteral(nlit);
    }

    void HandleVariableRef(ir::Expression *expr)
    {
        // A named member's property identifier is declaration syntax. The member
        // visitor handles the value or accessor use after visiting its receiver.
        if (expr->Parent() != nullptr && expr->Parent()->IsMemberExpression()) {
            auto *member = expr->Parent()->AsMemberExpression();
            if (!member->IsComputed() && member->Property() == expr) {
                return;
            }
        }
        auto *var = expr->Variable();
        if (var == nullptr || var->TsType() == nullptr || expr->TsType() == nullptr ||
            var->Declaration() == nullptr) {  // lambda invoke function
            return;
        }
        auto *declNode = var->Declaration()->Node();
        if (declNode->IsClassProperty()) {
            HandleDeclarationNode(uctx_, declNode);
        }
        if (declNode->IsClassDeclaration() || declNode->IsTSEnumDeclaration() || declNode->IsTSInterfaceDeclaration()) {
            return;
        }
        auto *bindingType = declNode->IsClassProperty() ? declNode->AsClassProperty()->TsType() : var->TsType();
        if (bindingType->IsMethodType()) {
            // Declaration references (including lowered accessor callees) do
            // not evaluate the property. Only checked value uses have a slot.
            if (expr->TsType()->IsMethodType() || expr->IsTSQualifiedName()) {
                return;
            }
            if (bindingType->AsMethodType()->IsAccessor()) {
                expr->SetTsType(GetHandledGetterSetterType(expr, bindingType));
            }
            return;
        }
        expr->SetTsType(LowerReadType(uctx_, expr->TsType(), bindingType));
    }

    void VisitIdentifier(ir::Identifier *id) override
    {
        HandleVariableRef(id);
    }

    void VisitTSQualifiedName(ir::TSQualifiedName *qname) override
    {
        HandleVariableRef(qname);
    }

    void VisitAssignmentExpression(ir::AssignmentExpression *aexpr) override
    {
        aexpr->SetRight(AdjustType(uctx_, aexpr->Right(), aexpr->Left()->TsType()));
        // The expression yields the converted value, whose representation can
        // be narrower than the storage slot (for example, Int stored in Object).
        aexpr->SetTsType(aexpr->Right()->TsType());
    }

    void VisitClassDefinition(ir::ClassDefinition *definition) override
    {
        // A bound reference also names its target in the generated class annotation,
        // even when the wrapper body no longer contains a call to that method.
        if (ir::MethodDefinition *method = definition->ReferencedMethod().method; method != nullptr) {
            HandleDeclarationNode(uctx_, method);
        }
    }

    void VisitClassProperty(ir::ClassProperty *prop) override
    {
        if (prop->Value() == nullptr) {
            return;
        }

        auto *expectedType = prop->TsType();
        if (expectedType == nullptr && prop->Key() != nullptr && prop->Key()->Variable() != nullptr) {
            expectedType = prop->Key()->Variable()->TsType();
        }
        if (expectedType == nullptr) {
            return;
        }

        prop->SetValue(AdjustType(uctx_, prop->Value(), expectedType));
    }

    void VisitParameterExpression(ir::ParameterExpression *pexpr) override
    {
        pexpr->AsParameterExpression()->SetInitializer(
            AdjustType(uctx_, pexpr->Initializer(), pexpr->Ident()->TsType()));
    }

    void VisitVariableDeclarator(ir::VariableDeclarator *vdecl) override
    {
        if (vdecl->Init() != nullptr) {
            vdecl->SetInit(AdjustType(uctx_, vdecl->Init(), vdecl->Id()->Variable()->TsType()));
        }
    }

    void VisitTSNonNullExpression(ir::TSNonNullExpression *nnexpr) override
    {
        if (nnexpr->Expr()->TsType()->IsVoidType()) {
            return;
        }
        if (nnexpr->Expr()->TsType()->IsPrimitiveType()) {
            ReplaceInParent(nnexpr, nnexpr->Expr());
            return;
        }
        nnexpr->SetTsType(uctx_->checker->GetNonNullishType(nnexpr->Expr()->TsType()));
    }

private:
    UnboxContext *uctx_;
    public_lib::Context *context_;
};
}  // namespace

void UnboxPhase::Setup()
{
    uctx_.Setup(Context());
    Context()->unreachableStatements.clear();
    Context()->unreachableExits.clear();
}

static void RecordLoweredExits(public_lib::Context *context, ir::AstNode const *root)
{
    std::unordered_set<ir::ScriptFunction const *> analyzed;
    root->IterateRecursivelyPostorder([&](ir::AstNode *node) {
        bool const hasFinally = node->IsTryStatement() && node->AsTryStatement()->FinallyBlock() != nullptr;
        if (!node->IsReturnStatement() && !hasFinally) {
            return;
        }
        auto const *function = util::Helpers::GetContainingFunction(node);
        ES2PANDA_ASSERT(function != nullptr);
        auto const *body = function->Body();
        // The first statement of a function is reachable by construction.
        // A later or nested return may be dead even if its type matches.
        if (node->IsReturnStatement() && node->Parent() == body && body->IsBlockStatement() &&
            body->AsBlockStatement()->Statements().front() == node) {
            return;
        }
        if (analyzed.insert(function).second) {
            checker::RecordReachability(context, checker::ControlFlowGraph(context->GetChecker(), body), body);
        }
    });
}

static void LowerBlock(UnboxContext *ctx, tir::Block &block, checker::Type const *resultType)
{
    for (auto &operation : block.statements) {
        if (auto *nested = std::get_if<tir::Block *>(&operation)) {
            LowerBlock(ctx, **nested, resultType);
            continue;
        }
        if (auto *selection = std::get_if<tir::Switch *>(&operation)) {
            LowerEvaluation(ctx, (*selection)->discriminant);
            for (auto &clause : (*selection)->cases) {
                if (clause.miss) {
                    clause.miss = LowerCondition(ctx, *clause.miss);
                }
                LowerBlock(ctx, clause.body, resultType);
            }
            continue;
        }
        if (auto *label = std::get_if<tir::Labelled *>(&operation)) {
            LowerBlock(ctx, (*label)->body, resultType);
            continue;
        }
        if (auto *loop = std::get_if<tir::Loop *>(&operation)) {
            if ((*loop)->condition) {
                (*loop)->condition = LowerCondition(ctx, *(*loop)->condition);
            }
            if ((*loop)->update != nullptr) {
                (*loop)->update = LowerValue(ctx, (*loop)->update);
            }
            LowerBlock(ctx, (*loop)->body, resultType);
            continue;
        }
        if (auto *region = std::get_if<tir::Try *>(&operation)) {
            LowerBlock(ctx, (*region)->body, resultType);
            for (auto &handler : (*region)->handlers) {
                LowerLocalSlot(ctx, handler.binding);
                LowerBlock(ctx, handler.body, resultType);
            }
            if ((*region)->finalizer) {
                LowerBlock(ctx, *(*region)->finalizer, resultType);
            }
            continue;
        }
        if (std::holds_alternative<tir::Jump>(operation)) {
            continue;
        }
        if (auto *branch = std::get_if<tir::If *>(&operation)) {
            (*branch)->condition = LowerCondition(ctx, (*branch)->condition);
            LowerBlock(ctx, (*branch)->consequent, resultType);
            LowerBlock(ctx, (*branch)->alternate, resultType);
            continue;
        }
        if (auto *ret = std::get_if<tir::Return>(&operation)) {
            ES2PANDA_ASSERT(resultType != nullptr);
            if (ret->value != nullptr) {
                auto *value = LowerValue(ctx, ret->value);
                ret->value = ret->resultEscapes ? ConvertValue(ctx, value, resultType) : value;
            }
            continue;
        }
        if (auto *thrown = std::get_if<tir::Throw>(&operation)) {
            auto *type = ctx->checker->GlobalBuiltinThrowableType();
            thrown->value = ConvertValue(ctx, LowerValue(ctx, thrown->value), type);
            continue;
        }
        if (auto *init = std::get_if<tir::InitializeField>(&operation)) {
            HandleDeclarationNode(ctx, init->field);
            auto *slot = init->field->TsType();
            if (init->value != nullptr) {
                init->value = ConvertValue(ctx, LowerValue(ctx, init->value), slot);
            } else if (slot->IsReferenceType() && !init->field->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
                init->value = LowerStorageDefault(ctx, init->field, slot);
            }
            continue;
        }
        LowerEvaluation(ctx, std::get<tir::Evaluate>(operation));
    }
}

static void LowerUninhabitedEntry(public_lib::Context *context, ir::ScriptFunction *function)
{
    auto &bodies = context->bodies;
    auto existing = bodies.find(function);
    auto *source = function->Body();
    if (existing == bodies.end() && (source == nullptr || !source->IsBlockStatement() ||
                                     function->Signature() == nullptr || !context->ShouldEmit(function))) {
        return;
    }
    auto *checker = context->GetChecker();
    if (!tir::HasUninhabitedParameter(checker->Relation(), function->Signature())) {
        return;
    }
    auto *allocator = context->Allocator();
    auto *trap = allocator->New<tir::Value>(tir::Value {function, tir::Trap {checker->GlobalNeverType()}});
    if (existing == bodies.end()) {
        tir::Block code {function->Scope(), ArenaVector<tir::Statement>(allocator->Adapter())};
        code.statements.emplace_back(tir::Evaluate {trap});
        tir::InstallBody(context, function, std::move(code));
    } else {
        auto &statements = existing->second->code.statements;
        statements.clear();
        statements.emplace_back(tir::Evaluate {trap});
    }
}

bool UnboxPhase::PerformForProgram(parser::Program *program)
{
    RecordLoweredExits(Context(), program->Ast());
    // Replace type annotations before visiting their children. Declarations
    // need the fully normalized tree and are lowered inside out.
    std::vector<ir::AstNode *> declarations;
    program->Ast()->PreTransformChildrenRecursively(
        [this](ir::AstNode *node) { return NormalizeNodeType(&uctx_, node); },
        [&declarations](ir::AstNode *node) {
            ES2PANDA_ASSERT(!node->IsForOfStatement());
            if (node->IsClassProperty() || node->IsScriptFunction() || node->IsVariableDeclarator()) {
                declarations.push_back(node);
            }
        });
    std::vector<std::pair<ir::ScriptFunction *, ir::BlockStatement *>> sources;
    for (auto *declaration : declarations) {
        HandleDeclarationNode(&uctx_, declaration);
        if (!declaration->IsScriptFunction()) {
            continue;
        }
        auto *function = declaration->AsScriptFunction();
        LowerUninhabitedEntry(Context(), function);
        auto const &bodies = Context()->bodies;
        if (auto it = bodies.find(function); it != bodies.end()) {
            auto &body = *it->second;
            sources.emplace_back(function, body.source);
            auto *result =
                function->IsDeclaredAsync() ? uctx_.checker->GlobalAnyType() : function->Signature()->ReturnType();
            LowerBlock(&uctx_, body.code, result);
            if (!tir::VerifyBody(uctx_.checker->Relation(), function, body)) {
                uctx_.checker->LogError(diagnostic::POSTCOND_FAILED, {"typed function body"}, function->Start());
                return false;
            }
        }
        if (auto *base = uctx_.checker->ImplicitSuperConstructor(function)) {
            // Imported bodies stay with their producer. Only the selected entry needs a physical prototype.
            HandleDeclarationNode(&uctx_, base->Function());
        }
    }

    UnboxVisitor visitor(&uctx_, Context());
    program->Ast()->IterateRecursivelyPostorder([&visitor](ir::AstNode *ast) { ast->Accept(&visitor); });

    for (auto *stmt : program->Ast()->Statements()) {
        RefineSourceRanges(stmt);
    }

    // Publish the original syntax to source consumers once AST rewriting
    // has finished. Emission uses the verified body exclusively.
    for (auto [function, source] : sources) {
        function->SetBody(source);
    }

    return true;
}

}  // namespace ark::es2panda::compiler
