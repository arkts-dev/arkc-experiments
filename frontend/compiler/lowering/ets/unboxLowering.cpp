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
#include "checker/typeCreation.h"
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrayType.h"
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
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "util/es2pandaMacros.h"

#include <algorithm>
#include <functional>
#include <initializer_list>
#include <string_view>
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

static bool TypeIsBoxedPrimitive(checker::Type const *tp)
{
    return tp != nullptr && tp->IsObjectType() && tp->AsObjectType()->IsBoxedPrimitive();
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

static ir::AstNode *NormalizeNodeType(UnboxContext *uctx, ir::AstNode *child)
{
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
            // The required declaration of a bridge may already have its
            // implicit slots installed if its owner was lowered first.
            auto offset = declaration->ArgCount() - source->ArgCount();
            return normalizeSlot(type, declaration->Params()[index + offset]->TsType(),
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
        // Instance entries keep the implicit receiver in register zero.
        auto const receiver = lowered->HasSignatureFlag(checker::SignatureFlags::STATIC) ? 0U : 1U;
        auto const offset = receiver + static_cast<size_t>(lowered->IsExtensionFunction());
        params.insert(params.begin() + offset, slots.begin(), slots.end());
        leading = slots.size();
        lowered = it->second->Apply(lowered);
    }
    func->SetSignature(lowered);
    for (size_t index = 0; index < lowered->ArgCount() - leading; ++index) {
        auto *parameter = func->Params()[index]->AsParameterExpression();
        auto const offset = index == 0 && lowered->IsExtensionFunction() ? 0U : leading;
        auto *type = lowered->Params()[index + offset]->TsType();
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

static checker::Signature const *UnboxMethod(UnboxContext *ctx, checker::Type const *primitive)
{
    auto *box = ctx->checker->MaybeBoxType(primitive)->AsObjectType();
    auto *method = box->GetOwnProperty(ctx->checker, checker::PropertyType::INSTANCE_METHOD,
                                       GetUnboxerMethodName(primitive));
    ES2PANDA_ASSERT(method != nullptr);
    auto const &methods = method->TsType()->AsMethodType()->CallSignatures();
    return PrimitiveImplementation(ctx, Span<checker::Signature const *const>(methods), {}, primitive);
}

static checker::Signature const *PrimitiveConversion(UnboxContext *ctx, checker::Type const *from,
                                                     checker::Type const *to)
{
    auto *box = ctx->checker->MaybeBoxType(from)->AsObjectType();
    auto *method = box->GetOwnProperty(ctx->checker, checker::PropertyType::STATIC_METHOD, GetUnboxerMethodName(to));
    ES2PANDA_ASSERT(method != nullptr);
    auto const &methods = method->TsType()->AsMethodType()->CallSignatures();
    return PrimitiveImplementation(ctx, Span<checker::Signature const *const>(methods), {from}, to);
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
        return ctx->allocator->New<tir::Value>(origin, tir::Cast {value, target});
    };
    if (source->IsVoidType()) {
        return cast(input, type);
    }

    using Kind = tir::CallSite::Kind;
    auto invoke = [&](Kind kind, checker::Signature const *method, checker::Type const *result) {
        ArenaVector<tir::Value const *> args(ctx->allocator->Adapter());
        args.push_back(input);
        tir::Call call {{kind, origin, result, method}, std::move(args)};
        return ctx->allocator->New<tir::Value>(origin, std::move(call));
    };
    if (source->IsPrimitiveType() && type->IsPrimitiveType()) {
        if (relation->IsIdenticalTo(source, type)) {
            return input;
        }
        return invoke(Kind::STATIC, PrimitiveConversion(ctx, source, type), type);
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
        return invoke(Kind::VIRTUAL, UnboxMethod(ctx, type), type);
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
static tir::Block LowerBlock(UnboxContext *ctx, tir::Block const &block, checker::Type const *resultType);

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
        auto *trap = ctx->allocator->New<tir::Value>(origin, tir::Trap {ctx->checker->GlobalNeverType()});
        if (read.receiver == nullptr) {
            return trap;
        }
        tir::Sequence sequence {ctx->allocator};
        sequence.code.statements.emplace_back(tir::Evaluate {read.receiver});
        sequence.result = trap;
        return ctx->allocator->New<tir::Value>(origin, std::move(sequence));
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
    return ctx->allocator->New<tir::Value>(origin, read);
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
    return ctx->allocator->New<tir::Value>(origin, access);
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
    return ctx->allocator->New<tir::Value>(origin, copy);
}

static tir::Value const *LowerStorageDefault(UnboxContext *ctx, ir::AstNode const *origin, checker::Type const *slot)
{
    auto *checker = ctx->checker;
    auto *relation = checker->Relation();
    if (slot->IsReferenceType()) {
        auto *undefined = checker->GlobalUndefinedType();
        if (relation->IsSubtypeOf(undefined, slot)) {
            return ctx->allocator->New<tir::Value>(origin, tir::Constant {undefined, std::monostate {}});
        }
        auto *null = checker->GlobalNullType();
        if (relation->IsIdenticalTo(null, slot)) {
            return ctx->allocator->New<tir::Value>(origin, tir::Constant {null, std::monostate {}});
        }
        if (slot->IsObjectType() && slot->AsObjectType()->IsBoxedPrimitive()) {
            auto const &constructors = slot->AsObjectType()->ConstructSignatures(checker);
            auto const ctor = std::find_if(constructors.begin(), constructors.end(), [](auto *signature) {
                return signature->ArgCount() == 0U && !signature->HasRestParameter();
            });
            if (ctor != constructors.end()) {
                tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, origin, slot, *ctor};
                return ctx->allocator->New<tir::Value>(
                    origin,
                    tir::Call {LowerCallSite(ctx, site), ArenaVector<tir::Value const *>(ctx->allocator->Adapter())});
            }
        }
        return ctx->allocator->New<tir::Value>(origin, tir::UninitializedReference {slot});
    }

    tir::Constant zero {slot, int64_t {0}};
    if (slot->IsBooleanType()) {
        zero.data = false;
    } else if (slot->IsCharType()) {
        zero.data = char16_t {0};
    } else if (slot->IsDoubleType() || slot->IsFloatType()) {
        zero.data = 0.0;
    }
    return ctx->allocator->New<tir::Value>(origin, zero);
}

static tir::Evaluate LowerEvaluation(UnboxContext *ctx, tir::Evaluate statement)
{
    if (auto *local = std::get_if<varbinder::LocalVariable *>(&statement.destination)) {
        auto *slot = *local;
        LowerLocalSlot(ctx, slot);
        if (std::holds_alternative<tir::DefaultValue>(statement.value->operation)) {
            statement.value = LowerStorageDefault(ctx, statement.value->origin, slot->TsType());
        } else {
            statement.value = ConvertValue(ctx, LowerValue(ctx, statement.value), slot->TsType());
        }
        return statement;
    }
    statement.value = LowerValue(ctx, statement.value);
    if (auto *field = std::get_if<tir::Field>(&statement.destination)) {
        *field = LowerField(ctx, *field);
        auto *slot = tir::FieldStorage(field->variable);
        statement.value = ConvertValue(ctx, statement.value, field->type);
        statement.value = ConvertValue(ctx, statement.value, slot->TsType());
    }
    return statement;
}

static tir::Value const *LowerValue(UnboxContext *ctx, tir::Value const *value)
{
    if (auto *sequence = std::get_if<tir::Sequence>(&value->operation)) {
        tir::Sequence result {ctx->allocator};
        result.code = LowerBlock(ctx, sequence->code, nullptr);
        result.result = LowerValue(ctx, sequence->result);
        return ctx->allocator->New<tir::Value>(value->origin, std::move(result));
    }
    if (auto *read = std::get_if<tir::LocalRead>(&value->operation)) {
        auto *slot = read->variable->TsType();
        if (read->refinement == nullptr) {
            return value->Type() == slot ? value : ctx->allocator->New<tir::Value>(value->origin, *read);
        }
        auto *type = LowerReadType(ctx, read->refinement, slot);
        // A source refinement need not narrow the erased carrier. For example,
        // a non-null T stored in Object can still erase to Any. Load the actual
        // register type and check the refinement separately in that case.
        if (slot->IsReferenceType() && !ctx->checker->Relation()->IsRuntimeSubtypeOf(type, slot)) {
            auto *load = ctx->allocator->New<tir::Value>(value->origin, tir::LocalRead {read->variable});
            return ctx->allocator->New<tir::Value>(value->origin, tir::Cast {load, type});
        }
        if (type == read->refinement) {
            return value;
        }
        return ctx->allocator->New<tir::Value>(value->origin, tir::LocalRead {read->variable, type});
    }
    if (auto *write = std::get_if<tir::LocalWrite>(&value->operation)) {
        auto *input = ConvertValue(ctx, LowerValue(ctx, write->value), write->variable->TsType());
        tir::LocalWrite result {write->variable, input, write->postfix};
        return ctx->allocator->New<tir::Value>(value->origin, result);
    }
    if (auto *field = std::get_if<tir::Field>(&value->operation)) {
        return LowerFieldRead(ctx, value->origin, *field);
    }
    if (auto *array = std::get_if<tir::ArrayAllocation>(&value->operation)) {
        auto *length = LowerValue(ctx, array->length);
        auto *element = array->type->IsResizableArrayType() ? ctx->checker->GlobalAnyType()
                                                            : tir::ArrayElementType(ctx->checker, array->type);
        auto *fill = array->fill == nullptr ? nullptr : ConvertValue(ctx, LowerValue(ctx, array->fill), element);
        return ctx->allocator->New<tir::Value>(value->origin,
                                               tir::ArrayAllocation {array->type, length, fill, array->kind});
    }
    if (auto *literal = std::get_if<tir::ArrayLiteral>(&value->operation)) {
        auto *element = tir::ArrayElementType(ctx->checker, literal->type);
        ArenaVector<tir::Value const *> inputs(ctx->allocator->Adapter());
        inputs.reserve(literal->elements.size());
        for (auto *input : literal->elements) {
            inputs.push_back(ConvertValue(ctx, LowerValue(ctx, input), element));
        }
        return ctx->allocator->New<tir::Value>(value->origin, tir::ArrayLiteral {literal->type, std::move(inputs)});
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
        return ctx->allocator->New<tir::Value>(value->origin, operation);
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
        return ctx->allocator->New<tir::Value>(value->origin, result);
    }
    if (std::holds_alternative<tir::Trap>(value->operation)) {
        return value;
    }
    if (auto *constant = std::get_if<tir::Constant>(&value->operation)) {
        auto *type = ctx->checker->MaybeUnboxType(constant->type);
        if (type == constant->type) {
            return value;
        }
        return ctx->allocator->New<tir::Value>(value->origin, tir::Constant {type, constant->data});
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
        return ctx->allocator->New<tir::Value>(value->origin,
                                               tir::StringConcat {std::move(parts), type, text->operation});
    }
    if (auto *check = std::get_if<tir::NonNull>(&value->operation)) {
        auto *operand = LowerValue(ctx, check->operand);
        if (operand->Type()->IsNeverType()) {
            return operand;
        }
        return ctx->allocator->New<tir::Value>(value->origin, tir::NonNull {operand, check->type});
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
            return ctx->allocator->New<tir::Value>(value->origin, tir::Cast {operand, cast->type, cast->mode});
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
        return ctx->allocator->New<tir::Value>(value->origin,
                                               tir::Conditional {condition, consequent, alternate, result});
    }

    if (std::holds_alternative<tir::ClosureAllocation>(value->operation) ||
        std::holds_alternative<tir::ObjectLiteral>(value->operation)) {
        auto const &allocations = ctx->varbinder->GetContext()->loweredAllocations;
        auto it = allocations.find(value);
        // The verifier rejects unresolved allocations before publication.
        return it == allocations.end() ? value : LowerValue(ctx, it->second);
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
        auto *type = site.ParameterType(i - offset);
        auto *storage = checker::RuntimeParameterType(site.target->Function()->Signature(), i - offset);
        auto *input = LowerValue(ctx, call.inputs[i]);
        auto *argument = ConvertValue(ctx, input, type);
        inputs.push_back(ConvertValue(ctx, argument, storage));
    }
    if (site.assignmentType != nullptr) {
        site.assignmentType = site.result->IsNeverType() ? nullptr : inputs.back()->Type();
    }
    return ctx->allocator->New<tir::Value>(value->origin, tir::Call {site, std::move(inputs)});
}

void UnboxPhase::Setup()
{
    uctx_.Setup(Context());
}

static tir::Statement LowerStatement(UnboxContext *ctx, tir::Statement const &statement,
                                     checker::Type const *resultType)
{
    auto lower = [&](tir::Block const &block) { return LowerBlock(ctx, block, resultType); };
    auto *allocator = ctx->allocator;
    if (auto *nested = std::get_if<tir::Block const *>(&statement)) {
        return allocator->New<tir::Block>(lower(**nested));
    }
    if (auto *selection = std::get_if<tir::Switch const *>(&statement)) {
        auto const &source = **selection;
        auto discriminant = LowerEvaluation(ctx, source.discriminant);
        ArenaVector<tir::Switch::Case> cases(allocator->Adapter());
        cases.reserve(source.cases.size());
        for (auto const &clause : source.cases) {
            auto miss = clause.miss;
            if (miss) {
                miss = LowerCondition(ctx, *miss);
            }
            cases.push_back({clause.origin, miss, lower(clause.body)});
        }
        return allocator->New<tir::Switch>(tir::Switch {source.origin, source.scope, discriminant, std::move(cases),
                                                        source.exhaustive, source.hasBreak});
    }
    if (auto *label = std::get_if<tir::Labelled const *>(&statement)) {
        return allocator->New<tir::Labelled>(
            tir::Labelled {(*label)->origin, lower((*label)->body), (*label)->hasBreak});
    }
    if (auto *loop = std::get_if<tir::Loop const *>(&statement)) {
        auto const &source = **loop;
        auto condition = source.condition;
        if (condition) {
            condition = LowerCondition(ctx, *condition);
        }
        auto *update = source.update == nullptr ? nullptr : LowerValue(ctx, source.update);
        return allocator->New<tir::Loop>(
            tir::Loop {source.origin, source.test, condition, lower(source.body), update, source.hasBreak});
    }
    if (auto *region = std::get_if<tir::Try const *>(&statement)) {
        auto const &source = **region;
        auto body = lower(source.body);
        ArenaVector<tir::Try::Catch> handlers(allocator->Adapter());
        handlers.reserve(source.handlers.size());
        for (auto const &handler : source.handlers) {
            LowerLocalSlot(ctx, handler.binding);
            handlers.push_back({handler.origin, handler.binding, handler.type, lower(handler.body)});
        }
        std::optional<tir::Block> finalizer;
        if (source.finalizer) {
            finalizer = lower(*source.finalizer);
        }
        return allocator->New<tir::Try>(
            tir::Try {source.origin, std::move(body), std::move(handlers), std::move(finalizer)});
    }
    if (auto *branch = std::get_if<tir::If const *>(&statement)) {
        return allocator->New<tir::If>(tir::If {LowerCondition(ctx, (*branch)->condition), lower((*branch)->consequent),
                                                lower((*branch)->alternate)});
    }
    if (auto *ret = std::get_if<tir::Return>(&statement)) {
        ES2PANDA_ASSERT(resultType != nullptr);
        if (ret->value == nullptr) {
            return *ret;
        }
        auto *value = LowerValue(ctx, ret->value);
        return tir::Return {ret->origin, ret->resultEscapes ? ConvertValue(ctx, value, resultType) : value,
                            ret->resultEscapes};
    }
    if (auto *thrown = std::get_if<tir::Throw>(&statement)) {
        auto *type = ctx->checker->GlobalBuiltinThrowableType();
        return tir::Throw {thrown->origin, ConvertValue(ctx, LowerValue(ctx, thrown->value), type)};
    }
    if (auto *init = std::get_if<tir::InitializeField>(&statement)) {
        HandleDeclarationNode(ctx, init->field);
        auto *slot = init->field->TsType();
        auto *value = init->value;
        if (value != nullptr) {
            value = ConvertValue(ctx, LowerValue(ctx, value), slot);
        } else if (slot->IsReferenceType() && !init->field->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
            value = LowerStorageDefault(ctx, init->field, slot);
        }
        return tir::InitializeField {init->field, value};
    }
    if (auto *evaluation = std::get_if<tir::Evaluate>(&statement)) {
        return LowerEvaluation(ctx, *evaluation);
    }
    return std::get<tir::Jump>(statement);
}

static tir::Block LowerBlock(UnboxContext *ctx, tir::Block const &block, checker::Type const *resultType)
{
    ArenaVector<tir::Statement> statements(ctx->allocator->Adapter());
    statements.reserve(block.statements.size());
    for (auto const &statement : block.statements) {
        statements.push_back(LowerStatement(ctx, statement, resultType));
    }
    return {block.scope, std::move(statements)};
}

static bool LowerBody(UnboxContext *ctx, ir::ScriptFunction *function)
{
    auto *context = ctx->varbinder->GetContext();
    auto &bodies = context->bodies;
    auto existing = bodies.find(function);
    auto *source = function->Body();
    if (existing == bodies.end() && (source == nullptr || !source->IsBlockStatement() ||
                                     function->Signature() == nullptr || !context->ShouldEmit(function))) {
        return true;
    }

    auto *checker = ctx->checker;
    tir::Block code {function->Scope(), ArenaVector<tir::Statement>(ctx->allocator->Adapter())};
    if (tir::HasUninhabitedParameter(checker->Relation(), function->Signature())) {
        auto *trap = ctx->allocator->New<tir::Value>(function, tir::Trap {checker->GlobalNeverType()});
        code.statements.emplace_back(tir::Evaluate {trap});
    } else if (existing != bodies.end()) {
        auto *result = function->IsDeclaredAsync() ? checker->GlobalAnyType() : function->Signature()->ReturnType();
        code = LowerBlock(ctx, existing->second->code, result);
    } else {
        return true;
    }

    if (!tir::VerifyBody(checker->Relation(), function, code)) {
        checker->LogError(diagnostic::POSTCOND_FAILED, {"typed function body"}, function->Start());
        return false;
    }
    if (existing == bodies.end()) {
        tir::InstallBody(context, function, std::move(code));
    } else {
        existing->second = ctx->allocator->New<tir::Body>(existing->second->source, std::move(code));
    }
    return true;
}

bool UnboxPhase::PerformForProgram(parser::Program *program)
{
    // Replace type annotations before visiting their children. Declarations
    // need the fully normalized tree and are lowered inside out.
    std::vector<ir::AstNode *> declarations;
    program->Ast()->PreTransformChildrenRecursively(
        [this](ir::AstNode *node) { return NormalizeNodeType(&uctx_, node); },
        [&declarations](ir::AstNode *node) {
            if (node->IsClassProperty() || node->IsVariableDeclarator() ||
                (node->IsScriptFunction() && !node->AsScriptFunction()->IsArrow())) {
                // A source arrow has no emitted signature. Its lifted
                // implementation and invocation entry own their parameters.
                declarations.push_back(node);
            } else if (node->IsClassDefinition()) {
                ir::MethodDefinition *target = node->AsClassDefinition()->ReferencedMethod().method;
                if (target != nullptr) {
                    declarations.push_back(target);
                }
            }
        });
    std::vector<std::pair<ir::ScriptFunction *, ir::BlockStatement *>> sources;
    for (auto *declaration : declarations) {
        HandleDeclarationNode(&uctx_, declaration);
        if (!declaration->IsScriptFunction()) {
            continue;
        }
        auto *function = declaration->AsScriptFunction();
        if (!LowerBody(&uctx_, function)) {
            return false;
        }
        auto const &bodies = Context()->bodies;
        if (auto it = bodies.find(function); it != bodies.end()) {
            sources.emplace_back(function, it->second->source);
        }
        if (auto *base = uctx_.checker->ImplicitSuperConstructor(function)) {
            // Imported bodies stay with their producer. Only the selected entry needs a physical prototype.
            HandleDeclarationNode(&uctx_, base->Function());
        }
    }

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
