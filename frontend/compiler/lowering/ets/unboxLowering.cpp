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
#include "checker/scopeContext.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/typeResolver.h"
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
#include "compiler/lowering/ets/unboxLowering.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "generated/tokenType.h"
#include "ir/astNode.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/module.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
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
#include "ir/expressions/sequenceExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/emptyStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forOfStatement.h"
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

#include <unordered_set>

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

static bool IsInAnnotationContext(ir::AstNode *node)
{
    while (node != nullptr && !(node->IsClassDefinition() && node->AsClassDefinition()->IsGlobal())) {
        if (node->IsAnnotationDeclaration() || node->IsAnnotationUsage()) {
            return true;
        }
        node = node->Parent();
    }
    return false;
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

static checker::Type *MaybeRecursivelyUnboxObjectType(UnboxContext *uctx, checker::Type *t)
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

static void NormalizeAllTypes(UnboxContext *uctx, ir::AstNode *ast)
{
    // Use preorder to avoid dealing with inner structure of type nodes: they are quickly replaced
    // by opaque nodes that have no children.
    ast->TransformChildrenRecursivelyPreorder(
        // clang-format off
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [uctx](ir::AstNode *child) -> ir::AstNode* {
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
                auto r = uctx->allocator->New<ir::OpaqueTypeNode>(NormalizeType(uctx, typeNodeType),
                                                                             uctx->allocator);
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
        });
        // clang-format on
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
    func->SetSignature(lowered);
    for (size_t index = 0; index < lowered->ArgCount(); ++index) {
        auto *parameter = func->Params()[index]->AsParameterExpression();
        auto *type = lowered->Params()[index]->TsType();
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
    if (IsUnboxingApplicable(propType) && prop->Key()->IsIdentifier()) {
        propType = MaybeRecursivelyUnboxType(uctx, propType);
        prop->Key()->Variable()->SetTsType(propType);
    }
    prop->SetTsType(propType);
}

static void HandleVariableDeclarator(UnboxContext *uctx, ir::VariableDeclarator *vdecl)
{
    if (IsUnboxingApplicable(vdecl->Id()->Variable()->TsType())) {
        auto *unboxedType = MaybeRecursivelyUnboxType(uctx, vdecl->Id()->Variable()->TsType());
        vdecl->SetTsType(unboxedType);
        vdecl->Id()->SetTsType(unboxedType);
        vdecl->Id()->Variable()->SetTsType(unboxedType);
    }
}

static void HandleDeclarationNode(UnboxContext *uctx, ir::AstNode *ast)  ///
{
    if (uctx->handled.count(ast) > 0) {
        return;
    }
    if (ast->IsScriptFunction()) {
        HandleScriptFunctionHeader(uctx, ast->AsScriptFunction());
    } else if (ast->IsMethodDefinition()) {
        HandleScriptFunctionHeader(uctx, ast->AsMethodDefinition()->Function());
    } else if (ast->IsClassProperty()) {
        HandleClassProperty(uctx, ast->AsClassProperty());
    } else if (ast->IsVariableDeclarator()) {
        HandleVariableDeclarator(uctx, ast->AsVariableDeclarator());
    }
    uctx->handled.insert(ast);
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
    std::initializer_list<checker::Type *> parameters, checker::Type *resultType = nullptr)
{
    checker::Signature const *selected = nullptr;
    for (auto *source : declarations) {
        auto *function = source->Function();
        HandleDeclarationNode(uctx, function);
        auto *prototype = function->Signature();
        if (prototype->ArgCount() != parameters.size() || prototype->HasRestParameter()) {
            continue;
        }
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

    const std::string_view unboxerName = GetUnboxerMethodName(unboxedType);

    auto *methodId = allocator->New<ir::Identifier>(unboxerName, allocator);
    auto *mexpr = util::NodeAllocator::ForceSetParent<ir::MemberExpression>(
        allocator, expr, methodId, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    auto *call = util::NodeAllocator::ForceSetParent<ir::CallExpression>(
        allocator, mexpr, ArenaVector<ir::Expression *>(allocator->Adapter()), nullptr, false);
    call->SetParent(parent);

    BindLoweredNode(uctx->varbinder, call);

    auto *methodVar = &*boxedType->AsObjectType()->InstanceMethods(uctx->checker).at(methodId->Name());
    methodId->SetVariable(methodVar);

    /* Ensure that calleeMethod's signature is updated to return an unboxed value */
    auto *calleeMethod = methodVar->Declaration()->Node();
    HandleDeclarationNode(uctx, calleeMethod);

    mexpr->SetTsType(methodVar->TsType());
    mexpr->SetObjectType(boxedType->AsObjectType());
    call->SetTsType(unboxedType);
    call->SetSignature(PrimitiveImplementation(uctx,
        Span<checker::Signature const *const>(methodVar->TsType()->AsMethodType()->CallSignatures()), {}, unboxedType));

    return call;
}

static ir::Expression *CreateToIntrinsicCallExpression(UnboxContext *uctx, checker::Type *toType,
                                                       checker::Type *exprType, ir::Expression *expr)
{
    auto *allocator = uctx->allocator;
    ES2PANDA_ASSERT(IsIntrinsicConvertiblePrimitive(exprType));

    auto *parent = expr->Parent();
    auto *boxedToType = uctx->checker->MaybeBoxType(toType)->AsObjectType();
    auto *boxedExprType = uctx->checker->MaybeBoxType(exprType)->AsObjectType();
    auto args = ArenaVector<ir::Expression *>(allocator->Adapter());
    auto name = util::UString("to" + checker::TypePrinter::ToString(boxedToType), allocator).View();

    auto *memberExpr = util::NodeAllocator::ForceSetParent<ir::MemberExpression>(
        allocator, allocator->New<ir::OpaqueTypeNode>(boxedExprType, allocator),
        allocator->New<ir::Identifier>(name, allocator), ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    args.push_back(expr);

    auto *call =
        util::NodeAllocator::ForceSetParent<ir::CallExpression>(allocator, memberExpr, std::move(args), nullptr, false);
    call->SetParent(parent);

    BindLoweredNode(uctx->varbinder, call);

    auto *methodVar = &*boxedExprType->StaticMethods(uctx->checker).at(name);
    memberExpr->Property()->SetVariable(methodVar);

    /* Ensure that calleeMethod's signature is updated to accept an unboxed value */
    auto *calleeMethod = methodVar->Declaration()->Node();
    HandleDeclarationNode(uctx, calleeMethod);

    memberExpr->SetTsType(methodVar->TsType());
    memberExpr->SetObjectType(boxedExprType);
    call->SetTsType(toType);
    call->SetSignature(PrimitiveImplementation(uctx,
        Span<checker::Signature const *const>(methodVar->TsType()->AsMethodType()->CallSignatures()), {exprType}, toType));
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

    auto const &constructors = boxedType->AsObjectType()->ConstructSignatures(uctx->checker);
    auto *signature = PrimitiveImplementation(uctx, Span<checker::Signature const *const>(constructors), {unboxedType});
    ES2PANDA_ASSERT(signature != nullptr);
    constrCall->SetTsType(boxedType);
    constrCall->SetSignature(signature);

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

    auto *res = CreateToIntrinsicCallExpression(uctx, toConvertUnboxed, actualType, expr);
    auto range = expr->Range();
    SetSourceRangesRecursively(res, range);
    res->SetRange(range);

    return res;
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
        SetSourceRangesRecursively(res, range);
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
    expectedType = uctx->checker->GetApparentType(expectedType);
    // Admission compares completed union normal forms. Use the same source
    // view to select value conversion; the original expression and its generic
    // declaration slot still retain their own types and required runtime guards.
    checker::Type *actualType = uctx->checker->Analyzer().CheckNode(expr);
    auto *boxedSource = uctx->checker->Relation()->GetConversionBound(actualType);

    if (actualType->IsVoidType()) {
        return expr;
    }
    if (IsInAnnotationContext(expr) && actualType->IsPrimitiveType() && TypeIsBoxedPrimitive(expectedType)) {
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

static void AdjustCallArgsForCallee(UnboxContext *uctx, ir::ScriptFunction *func, checker::Signature const *callSig,
                                    ArenaVector<ir::Expression *> &arguments)
{
    // NOLINTNEXTLINE(modernize-loop-convert)
    for (size_t i = 0; i < arguments.size(); i++) {
        auto *arg = arguments[i];

        if (i >= func->Signature()->Params().size()) {
            auto *restVar = callSig->RestVar();
            if (restVar != nullptr &&
                !arg->IsSpreadElement()) {  // NOTE(gogabr) should we try to unbox spread elements?
                auto *restType = restVar->TsType();
                auto *restElemType = restType->IsTupleType()
                                         ? restType->AsTupleType()->GetTypeAtIndex(i - callSig->ArgCount())
                                         : uctx->checker->GetElementTypeOfArray(restType);
                arguments[i] = AdjustType(uctx, arg, restElemType);
            }
        } else {
            auto *origSigType = func->Signature()->Params()[i]->TsType();
            if (origSigType->IsPrimitiveType()) {
                arguments[i] = AdjustType(uctx, arg, origSigType);
            } else {
                arguments[i] = AdjustType(uctx, arg, callSig->Params()[i]->TsType());
            }
        }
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

static void HandleForOfStatement([[maybe_unused]] UnboxContext *uctx, [[maybe_unused]] ir::ForOfStatement *forOf)
{
    ES2PANDA_UNREACHABLE();
}

// Borrowed from arithmetic.cpp, didn't want to make it public -- gogabr
static checker::Type *EffectiveTypeOfNumericOrEqualsOp(checker::Checker *checker, checker::Type *left,
                                                       checker::Type *right)
{
    if (left->IsDoubleType() || right->IsDoubleType()) {
        return checker->GlobalDoubleType();
    }
    if (left->IsFloatType() || right->IsFloatType()) {
        return checker->GlobalFloatType();
    }
    if (left->IsLongType() || right->IsLongType()) {
        return checker->GlobalLongType();
    }
    if (left->IsCharType() && right->IsCharType()) {
        return checker->GlobalCharType();
    }
    if (left->IsBooleanType() && right->IsBooleanType()) {
        return checker->GlobalBooleanType();
    }
    return checker->GlobalIntType();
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
    explicit UnboxVisitor(UnboxContext *uctx) : uctx_(uctx) {}

    inline checker::Type *GetArrayElementType(checker::Type *arrType)
    {
        return uctx_->checker->GetElementTypeOfArray(arrType);
    }

    void VisitReturnStatement(ir::ReturnStatement *retStmt) override
    {
        if (retStmt->Argument() == nullptr) {
            return;
        }
        ir::ScriptFunction *nearestScriptFunction = nullptr;
        for (ir::AstNode *curr = retStmt; curr != nullptr; curr = curr->Parent()) {
            if (curr->IsScriptFunction()) {
                nearestScriptFunction = curr->AsScriptFunction();
                break;
            }
        }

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
        if (!call->Signature()->HasFunction()) {
            for (auto *&arg : call->Arguments()) {
                arg = AdjustType(uctx_, arg, uctx_->checker->MaybeBoxType(arg->TsType()));
            }
            return;
        }

        auto *func = call->Signature()->Function();

        HandleDeclarationNode(uctx_, func);
        call->SetSignature(LowerCallSignature(uctx_, call->Signature(), func));
        AdjustCallArgsForCallee(uctx_, func, call->Signature(), call->Arguments());

        if (call->Signature()->HasSignatureFlag(checker::SignatureFlags::THIS_RETURN_TYPE)) {
            // Checking already bound the receiver, including super calls. The
            // lowering context is not a second authority for that result type.
            call->SetTsType(call->Signature()->ReturnType());
        } else if (auto *returnType = call->Signature()->ReturnType(); returnType->IsPrimitiveType()) {
            call->SetTsType(returnType);
        }
    }

    void VisitNewClassInstanceExpression(ir::NewClassInstanceExpression *call) override
    {
        auto *func = call->Signature()->Function();
        HandleDeclarationNode(uctx_, func);
        call->SetSignature(LowerCallSignature(uctx_, call->Signature(), func));
        AdjustCallArgsForCallee(uctx_, func, call->Signature(), call->GetArguments());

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

    void HandleEqualityOrInequality(ir::BinaryExpression *bexpr)
    {
        auto *leftTp = bexpr->Left()->TsType();
        auto *rightTp = bexpr->Right()->TsType();

        auto *newLeftTp = uctx_->checker->MaybeUnboxType(leftTp);
        auto *newRightTp = uctx_->checker->MaybeUnboxType(rightTp);
        constexpr auto NUMERIC = checker::TypeFlag::NUMERIC | checker::TypeFlag::CHAR;
        auto const numericPair = newLeftTp->HasTypeFlag(NUMERIC) && newRightTp->HasTypeFlag(NUMERIC);
        auto const booleanPair = newLeftTp->IsBooleanType() && newRightTp->IsBooleanType();

        checker::Type *opType = nullptr;
        // Primitive representation alone does not imply a numeric conversion.
        // In particular Boolean/number and void/value equality must not look up
        // nonexistent Boolean.toInt or void.toInt conversion intrinsics.
        if (numericPair || booleanPair) {
            bexpr->SetLeft(AdjustType(uctx_, bexpr->Left(), newLeftTp));
            bexpr->SetRight(AdjustType(uctx_, bexpr->Right(), newRightTp));

            opType = EffectiveTypeOfNumericOrEqualsOp(uctx_->checker, newLeftTp, newRightTp);
            bexpr->SetLeft(InsertConversionBetweenPrimitivesIfNeeded(uctx_, bexpr->Left(), opType));
            bexpr->SetRight(InsertConversionBetweenPrimitivesIfNeeded(uctx_, bexpr->Right(), opType));
        } else {
            bexpr->SetLeft(AdjustType(uctx_, bexpr->Left(), uctx_->checker->MaybeBoxType(leftTp)));
            bexpr->SetRight(AdjustType(uctx_, bexpr->Right(), uctx_->checker->MaybeBoxType(rightTp)));
            opType = bexpr->OperationType();
        }

        bexpr->SetOperationType(opType);
        bexpr->SetTsType(uctx_->checker->GlobalBooleanType());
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

    void VisitBinaryExpression(ir::BinaryExpression *bexpr) override
    {
        if (bexpr->IsArithmetic() || bexpr->IsBitwise() ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_LESS_THAN ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_GREATER_THAN ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_LEFT_SHIFT ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_RIGHT_SHIFT ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT) {
            HandleArithmeticLike(bexpr);
            return;
        }
        if (bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_EQUAL ||
            bexpr->OperatorType() == lexer::TokenType::PUNCTUATOR_NOT_EQUAL) {
            HandleEqualityOrInequality(bexpr);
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

    static int GetNumberLiteral(ir::Expression *expr)  // NOTE(gogabr): should use code from ConstantExpressionLowering
    {
        if (expr->IsNumberLiteral()) {
            return static_cast<int>(expr->AsNumberLiteral()->Number().GetDouble());
        }
        // References to temp variables can appear in lowerings
        if (expr->IsIdentifier()) {
            auto *declNode = expr->Variable()->Declaration()->Node()->Parent()->AsVariableDeclarator();
            auto *initVal = declNode->Init();
            while (initVal->IsTSAsExpression()) {
                initVal = initVal->AsTSAsExpression()->Expr();
            }
            ES2PANDA_ASSERT(initVal->IsNumberLiteral());
            return initVal->AsNumberLiteral()->Number().GetInt();
        }
        ES2PANDA_UNREACHABLE();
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
            if (!(propType->IsMethodType() && propType->AsMethodType()->IsAccessor())) {
                return;
            }
            propType = GetHandledGetterSetterType(mexpr, propType);
        } else if (mexpr->Property()->Variable() != nullptr) {
            /* Adjustment needed for Readonly<T> types and possibly some other cases */
            mexpr->Property()->Variable()->SetTsType(propType);
        }
        if (IsRecursivelyUnboxed(propType)) {
            mexpr->Property()->SetTsType(propType);
            mexpr->SetTsType(propType);
        }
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
            receiver = uctx_->checker->GetApparentType(mexpr->Object()->TsType());
            mexpr->SetReceiverType(receiver);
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
            /* Getters are already handled in a lowering, we need a primtive as an index */
            if (TypeIsBoxedPrimitive(mexpr->Property()->TsType())) {
                mexpr->SetProperty(InsertUnboxing(uctx_, mexpr->Property()));
            }

            if (receiver->IsTupleType()) {
                auto *tupType = receiver->AsTupleType();
                auto index = GetNumberLiteral(mexpr->Property());
                ES2PANDA_ASSERT(index >= 0 && (size_t)index < tupType->GetTupleSize());
                mexpr->SetTsType(tupType->GetTupleTypesList()[index]);
            } else if (receiver->IsArrayType()) {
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

    void VisitNewArrayInstanceExpression(ir::NewArrayInstanceExpression *nexpr) override
    {
        auto unboxedType = MaybeRecursivelyUnboxType(uctx_, nexpr->TsType());
        nexpr->SetTsType(unboxedType);
        nexpr->TypeReference()->SetTsType(GetArrayElementType(unboxedType));

        nexpr->SetDimension(
            AdjustType(uctx_, nexpr->Dimension(), uctx_->checker->MaybeUnboxType(nexpr->Dimension()->TsType())));
    }

    void VisitNewMultiDimArrayInstanceExpression(ir::NewMultiDimArrayInstanceExpression *nexpr) override
    {
        auto *unboxedType = MaybeRecursivelyUnboxType(uctx_, nexpr->TsType());
        nexpr->SetTsType(unboxedType);

        auto toUnbox = unboxedType;
        for (auto &dim : nexpr->Dimensions()) {
            dim = AdjustType(uctx_, dim, uctx_->checker->MaybeUnboxType(dim->TsType()));
            toUnbox = GetArrayElementType(toUnbox);
        }

        nexpr->TypeReference()->SetTsType(toUnbox);
        nexpr->SetSignature(
            uctx_->checker->CreateBuiltinArraySignature(unboxedType->AsArrayType(), nexpr->Dimensions().size()));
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
        auto *bindingType = var->TsType();
        if (bindingType->IsMethodType()) {
            // Declaration references (including lowered accessor callees) do
            // not evaluate the property. Only checked value uses have a slot.
            if (expr->TsType()->IsMethodType() || expr->IsTSQualifiedName()) {
                return;
            }
            if ((bindingType->IsMethodType() && bindingType->AsMethodType()->IsAccessor())) {
                expr->SetTsType(GetHandledGetterSetterType(expr, bindingType));
            }
            return;
        }
        if (bindingType->IsPrimitiveType()) {
            expr->SetTsType(bindingType);
        } else if (expr->TsType()->IsPrimitiveType()) {
            expr->SetTsType(uctx_->checker->MaybeBoxType(expr->TsType()));
        } else {
            expr->SetTsType(NormalizeType(uctx_, expr->TsType()));
        }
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

    // NOLINTNEXTLINE(misc-non-private-member-variables-in-classes, readability-identifier-naming, G.NAM.03-CPP)
    UnboxContext *uctx_;
};
}  // namespace

//  Extracted just to avoid large depth of method 'SetUpBuiltinConstructorsAndMethods(UnboxContext *uctx)'.
static void HandleInstanceMethodsDeclaration(checker::Type *tp, UnboxContext *uctx)
{
    for (auto [_, var] : tp->AsObjectType()->InstanceMethods(uctx->checker)) {
        auto *nd = var->Declaration()->Node();
        HandleDeclarationNode(uctx, nd);
        if (nd->IsMethodDefinition()) {
            for (auto overload : nd->AsMethodDefinition()->Overloads()) {
                HandleDeclarationNode(uctx, overload);
            }
        }
    }
}

//  Extracted just to avoid large depth of method 'SetUpBuiltinConstructorsAndMethods(UnboxContext *uctx)'.
static void HandleStaticMethodDeclaration(checker::Type *tp, UnboxContext *uctx)
{
    for (auto [_, var] : tp->AsObjectType()->StaticMethods(uctx->checker)) {
        auto *nd = var->Declaration()->Node();
        HandleDeclarationNode(uctx, nd);
        if (nd->IsMethodDefinition()) {
            for (auto overload : nd->AsMethodDefinition()->Overloads()) {
                HandleDeclarationNode(uctx, overload);
            }
        }
    }
}

// We need to convert function declarations that can be referenced even without explicit mention
// in the source code.
static void SetUpBuiltinConstructorsAndMethods(UnboxContext *uctx)
{
    auto *checker = uctx->checker;
    auto setUpType = [uctx, checker](checker::Type *tp) {
        if (tp == nullptr || !tp->IsObjectType()) {
            return;
        }
        for (auto *sig : tp->AsObjectType()->ConstructSignatures(checker)) {
            HandleDeclarationNode(uctx, sig->Function());
        }
        HandleInstanceMethodsDeclaration(tp, uctx);
        HandleStaticMethodDeclaration(tp, uctx);
    };

    for (auto tpix = static_cast<size_t>(checker::GlobalTypeId::OBJECT_BUILTIN);
         tpix <= static_cast<size_t>(checker::GlobalTypeId::BIG_INT_BUILTIN); ++tpix) {
        setUpType(checker->GetGlobalTypesHolder()->GlobalTypes().at(tpix));
    }
}

void UnboxPhase::Setup()
{
    uctx_.Setup(Context());
    SetUpBuiltinConstructorsAndMethods(&uctx_);
}

static void LowerUnreachableReturns(UnboxContext *uctx, ir::AstNode *root)
{
    std::unordered_set<ir::AstNode const *> unreachable;
    root->IterateRecursively([&](ir::AstNode *node) {
        if (!node->IsScriptFunction() || node->AsScriptFunction()->Body() == nullptr) {
            return;
        }
        checker::ControlFlowGraph graph(uctx->checker, node->AsScriptFunction()->Body());
        for (auto const &point : graph.Nodes()) {
            if (point.operation == checker::FlowOperation::STATEMENT && point.source->IsReturnStatement() &&
                !graph.IsReachable(point.source, checker::FlowOperation::STATEMENT)) {
                unreachable.insert(point.source);
            }
        }
    });
    root->TransformChildrenRecursively([&](ir::AstNode *node) -> ir::AstNode * {
        if (unreachable.count(node) == 0) {
            return node;
        }
        // A dead return can have a checked operand unrelated to its function's
        // result. Emitting its return opcode would violate the method's ABI,
        // even though source execution cannot reach it. Remove the completion,
        // retaining its checked operand and all nested function/scope identities
        // for the remaining lowerings. RETURN_EXIT reachability is insufficient:
        // a finalizer can replace a return whose operand really does execute.
        auto *statement = node->AsReturnStatement();
        auto *argument = statement->Argument();
        statement->SetArgument(nullptr);
        ir::Statement *replacement;
        if (argument == nullptr) {
            replacement = uctx->allocator->New<ir::EmptyStatement>();
        } else {
            ES2PANDA_ASSERT(argument->TsType() != nullptr);
            replacement = uctx->allocator->New<ir::ExpressionStatement>(argument);
            argument->SetParent(replacement);
        }
        replacement->SetParent(node->Parent());
        replacement->SetRange(node->Range());
        auto *function =
            util::Helpers::FindAncestorGivenByType(replacement, ir::AstNodeType::SCRIPT_FUNCTION)->AsScriptFunction();
        // The wrapper introduces no binding or scope. Check that real statement
        // against its already checked input; rebinding the input would corrupt
        // its existing nested declarations. Keep completion effects disposable.
        checker::SavedCheckerContext context(uctx->checker, checker::CheckerStatus::NO_OPTS,
                                             ContainingClass(replacement), function->Signature());
        checker::ScopeContext scope(uctx->checker, NearestScope(replacement));
        uctx->checker->Analyzer().CheckNode(replacement);
        return replacement;
    });
}

bool UnboxPhase::PerformForProgram(parser::Program *program)
{
    LowerUnreachableReturns(&uctx_, program->Ast());
    program->Ast()->IterateRecursively([checker = uctx_.checker](ir::AstNode *node) {
        if (node->IsTryStatement() && node->AsTryStatement()->HasFinalizer()) {
            auto *statement = node->AsTryStatement();
            // Refresh generated/rewritten finalizers before types describe
            // primitive slots instead of source values. Emission consumes this
            // existing completion product, without reinterpreting erased types.
            // LEGACY condition/effect computers remain documented in the common
            // graph; this query adds no independent value-flow proof.
            checker::ControlFlowGraph graph(checker, statement->FinallyBlock());
            statement->SetFinallyCanCompleteNormally(graph.IsReachable(graph.NormalExit()));
        }
    });
    NormalizeAllTypes(&uctx_, program->Ast());

    program->Ast()->IterateRecursivelyPostorder([uctx = &uctx_](ir::AstNode *ast) {
        if (ast->IsClassProperty() || ast->IsScriptFunction() || ast->IsVariableDeclarator()) {
            HandleDeclarationNode(uctx, ast);
        } else if (ast->IsForOfStatement()) {
            HandleForOfStatement(uctx, ast->AsForOfStatement());
        }
    });

    UnboxVisitor visitor(&uctx_);
    program->Ast()->IterateRecursivelyPostorder([&visitor](ir::AstNode *ast) { ast->Accept(&visitor); });

    for (auto *stmt : program->Ast()->Statements()) {
        RefineSourceRanges(stmt);
    }
    uctx_.checker->ClearApparentTypes();

    return true;
}

}  // namespace ark::es2panda::compiler
