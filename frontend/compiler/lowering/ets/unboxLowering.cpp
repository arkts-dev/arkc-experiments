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
#include "compiler/tir/build.h"
#include "compiler/tir/value.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "generated/tokenType.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "libarkbase/utils/small_vector.h"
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
        if (child->Parent()->IsAnnotationUsage()) {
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
    if (prop->Storage()->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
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
    vdecl->ForEachBinding([&](ir::Identifier *id) {
        auto *slot = id->Variable();
        if (LowerLocalSlot(uctx, slot)) {
            id->SetTsType(slot->TsType());
            if (vdecl->Id() == id) {
                vdecl->SetTsType(slot->TsType());
            }
        }
    });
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

static tir::ValueBuilder Values(UnboxContext *ctx, ir::AstNode const *origin)
{
    return {ctx->varbinder->GetContext(), origin};
}

template <class T>
static Span<T const> Freeze(ArenaAllocator *allocator, std::vector<T> const &values)
{
    if (values.empty()) {
        return {};
    }
    auto *data = allocator->New<T[]>(values.size());
    std::copy(values.begin(), values.end(), data);
    return {data, values.size()};
}

static tir::ReferenceGuard const *LowerGuard(UnboxContext *ctx, checker::Type const *source,
                                             checker::Type const *target)
{
    auto check = checker::GetReferenceCastCheck(ctx->checker, source, target);
    // Lambda lowering projects a callable onto its own invocation interface.
    // The value already has that descriptor. Arity checks still apply.
    if (!check.rejectsUndefined && source->IsArrowType() && check.carrier != nullptr && check.carrier->IsObjectType()) {
        checker::RuntimeTypeQuery runtime(source->Domain());
        if (runtime.Get(source) == runtime.Get(check.carrier)) {
            check.carrier = nullptr;
        }
    }
    using Arity = tir::ReferenceGuard::Arity;
    Arity const *arity = nullptr;
    if (!check.functionArities.empty()) {
        arity = ctx->allocator->New<Arity>(
            Arity {Freeze(ctx->allocator, check.functionArities), Freeze(ctx->allocator, check.alternatives)});
    }
    bool trap = check.kind == checker::ReferenceCastCheck::Kind::THROW_ON_SUCCESS;
    return ctx->allocator->New<tir::ReferenceGuard>(
        tir::ReferenceGuard {source, target, check.carrier, arity, check.rejectsUndefined, trap});
}

static tir::ReferenceGuard const *LowerUncheckedRead(UnboxContext *ctx, checker::Type const *unchecked,
                                                    checker::Type const *target)
{
    return unchecked == nullptr ? nullptr : LowerGuard(ctx, unchecked, ctx->checker->MaybeBoxType(target));
}

static tir::ArrayRead LowerArrayRead(UnboxContext *ctx, checker::Type const *array, checker::Type const *element)
{
    auto *unchecked = tir::ArrayGuardSource(ctx->checker->Relation(), array, element);
    // Even a well-typed reference array can contain an uninitialized slot.
    return {LowerUncheckedRead(ctx, unchecked, element),
            element->IsReferenceType() && ctx->checker->Relation()->IsDisjointFromUndefined(element)};
}

static tir::Value const *ReferenceCast(UnboxContext *ctx, tir::ValueBuilder const &values, tir::Value const *input,
                                        checker::Type const *type, tir::Cast::Mode mode = tir::Cast::Mode::REQUIRED)
{
    auto *source = input->Type();
    if (source->IsNeverType() ||
        (mode == tir::Cast::Mode::SOURCE_ASSERTION && ctx->checker->Relation()->IsIdenticalTo(source, type))) {
        return input;
    }
    if (source->IsVoidType()) {
        source = ctx->checker->GlobalUndefinedType();
    }
    return values.CreatePhysicalCast({input, type, mode, LowerGuard(ctx, source, type)});
}

static bool HasObjectReceiver(UnboxContext *ctx, checker::Type const *type)
{
    // A non-nullish generic can still erase to Any. Object.toString requires
    // both a source-level guarantee and a compatible VM receiver.
    if (!type->IsReferenceType() || type->IsStringType()) {
        return false;
    }
    auto *object = ctx->checker->GlobalObjectType();
    auto *relation = ctx->checker->Relation();
    return relation->IsSubtypeOf(type, object) && relation->IsRuntimeSubtypeOf(type, object);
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
    auto values = Values(ctx, origin);
    if (source->IsVoidType()) {
        return ReferenceCast(ctx, values, input, type);
    }

    using Kind = tir::CallSite::Kind;
    auto invoke = [&](Kind kind, checker::Signature const *method, checker::Type const *result) {
        ArenaVector<tir::Value const *> args(ctx->allocator->Adapter());
        args.push_back(input);
        return values.CreateCall({kind, origin, result, method}, std::move(args));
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
            input = ReferenceCast(ctx, values, input, box);
        }
        return invoke(Kind::VIRTUAL, UnboxMethod(ctx, type), type);
    }
    return relation->IsRuntimeSubtypeOf(input->Type(), type) ? input : ReferenceCast(ctx, values, input, type);
}

// Flow refinement changes the type observed on a read, never the register
// holding the local. The runtime type query projects nested array elements.
static checker::Type const *LowerReadType(UnboxContext *ctx, checker::Type const *checked, checker::Type const *slot)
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
    if (predicate.kind == tir::Condition::Kind::IS_NOT_NULLISH) {
        predicate.domain = ctx->checker->Relation()->GetNullishDomain(predicate.operand->Type());
    }
    return condition;
}

static tir::FieldLayout const *LowerFieldLayout(UnboxContext *ctx, varbinder::Variable const *variable)
{
    auto *slot = const_cast<ir::ClassProperty *>(tir::FieldStorage(variable));
    if (auto it = ctx->fields.find(slot); it != ctx->fields.end()) {
        return it->second;
    }
    HandleDeclarationNode(ctx, slot);
    auto *layout = ctx->allocator->New<tir::FieldLayout>(tir::FieldLayout::From(slot));
    ctx->fields.emplace(slot, layout);
    return layout;
}

static tir::Field LowerField(UnboxContext *ctx, tir::Field field)
{
    auto *layout = LowerFieldLayout(ctx, field.variable);
    field.layout = layout;
    if (field.receiver != nullptr) {
        field.receiver = ConvertValue(ctx, LowerValue(ctx, field.receiver), layout->owner);
        auto *type = field.type != nullptr ? field.type : layout->declared;
        field.type = LowerReadType(ctx, type, layout->storage);
    } else {
        field.type = layout->storage;
    }
    return field;
}

static tir::Value const *LowerFieldRead(UnboxContext *ctx, ir::AstNode const *origin, tir::Field const &field)
{
    auto values = Values(ctx, origin);
    auto read = LowerField(ctx, field);
    auto *type = read.layout->storage;
    auto *relation = ctx->checker->Relation();
    if (relation->IsSubtypeOf(type, ctx->checker->GlobalNeverType())) {
        auto *trap = values.CreateTrap();
        if (read.receiver == nullptr) {
            return trap;
        }
        tir::Sequence sequence {ctx->allocator};
        sequence.code.statements.emplace_back(tir::Evaluate {read.receiver});
        sequence.result = trap;
        return values.CreateSequence(std::move(sequence));
    }

    read.readCheck = read.RequiredCheck(relation);
    if (tir::NeedsReadGuard(relation, read.ReadCarrier(), read.type)) {
        read.guard = LowerGuard(ctx, read.ReadCarrier(), read.type);
    }
    return values.CreateFieldRead(read);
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
        auto *element = tir::ArrayElementType(ctx->checker, access.arrayType);
        read->checks = LowerArrayRead(ctx, access.arrayType, element);
        access.type = read->index->Type()->IsNeverType() ? ctx->checker->GlobalNeverType() : element;
    } else if (auto *store = std::get_if<tir::ArrayAccess::Store>(&access.operation)) {
        store->index = LowerValue(ctx, store->index);
        auto *element = tir::ArrayElementType(ctx->checker, access.arrayType);
        store->value = ConvertValue(ctx, LowerValue(ctx, store->value), element);
        access.type = store->index->Type()->IsNeverType() ? ctx->checker->GlobalNeverType() : store->value->Type();
    } else {
        access.type = ctx->checker->GlobalIntType();
    }
    return Values(ctx, origin).CreateArrayAccess(access);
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
        auto *unchecked = tir::ErasureGuardSource(ctx->checker->Relation(), function->Signature()->ReturnType(), result);
        site.guard = LowerUncheckedRead(ctx, unchecked, result);
    }
    return site;
}

static tir::Value const *LowerArrayCopy(UnboxContext *ctx, ir::AstNode const *origin, tir::ArrayCopy copy)
{
    copy.input = LowerValue(ctx, copy.input);
    if (copy.input->Type()->IsNeverType()) {
        return copy.input;
    }
    std::optional<tir::ArrayCopy::Calls> calls;
    if (copy.calls != nullptr) {
        calls = tir::ArrayCopy::Calls {LowerCallSite(ctx, copy.calls->length), LowerCallSite(ctx, copy.calls->element)};
        copy.calls = &*calls;
    }
    auto *element = copy.calls ? copy.calls->element.result : tir::ArrayElementType(ctx->checker, copy.input->Type());
    if (!copy.calls) {
        copy.checks = LowerArrayRead(ctx, copy.input->Type(), element);
    }
    copy.element->SetTsType(const_cast<checker::Type *>(element));
    auto *result = tir::ArrayElementType(ctx->checker, copy.type);
    copy.converted = ConvertValue(ctx, LowerValue(ctx, copy.converted), result);
    return Values(ctx, origin).CreateArrayCopy(copy);
}

static tir::Value const *LowerStorageDefault(UnboxContext *ctx, ir::AstNode const *origin, checker::Type const *slot)
{
    auto values = Values(ctx, origin);
    auto *checker = ctx->checker;
    auto *relation = checker->Relation();
    if (slot->IsReferenceType()) {
        auto *undefined = checker->GlobalUndefinedType();
        if (relation->IsSubtypeOf(undefined, slot)) {
            return values.CreateUndefined();
        }
        auto *null = checker->GlobalNullType();
        if (relation->IsIdenticalTo(null, slot)) {
            return values.CreateConstant({null, std::monostate {}});
        }
        if (slot->IsObjectType() && slot->AsObjectType()->IsBoxedPrimitive()) {
            auto const &constructors = slot->AsObjectType()->ConstructSignatures(checker);
            auto const ctor = std::find_if(constructors.begin(), constructors.end(), [](auto *signature) {
                return signature->ArgCount() == 0U && !signature->HasRestParameter();
            });
            if (ctor != constructors.end()) {
                tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, origin, slot, *ctor};
                ArenaVector<tir::Value const *> args(ctx->allocator->Adapter());
                return values.CreateCall(LowerCallSite(ctx, site), std::move(args));
            }
        }
        return values.CreateUninitializedReference(slot);
    }

    tir::Constant zero {slot, int64_t {0}};
    if (slot->IsBooleanType()) {
        zero.data = false;
    } else if (slot->IsCharType()) {
        zero.data = char16_t {0};
    } else if (slot->IsDoubleType() || slot->IsFloatType()) {
        zero.data = 0.0;
    }
    return values.CreateConstant(zero);
}

static tir::Evaluate LowerEvaluation(UnboxContext *ctx, tir::Evaluate statement)
{
    if (auto *local = std::get_if<varbinder::LocalVariable *>(&statement.destination)) {
        auto *slot = *local;
        LowerLocalSlot(ctx, slot);
        if (statement.value->Is<tir::DefaultValue>()) {
            statement.value = LowerStorageDefault(ctx, statement.value->origin, slot->TsType());
        } else {
            statement.value = ConvertValue(ctx, LowerValue(ctx, statement.value), slot->TsType());
        }
        return statement;
    }
    statement.value = LowerValue(ctx, statement.value);
    if (auto *destination = statement.FieldDestination()) {
        auto field = LowerField(ctx, *destination);
        auto *value = ConvertValue(ctx, statement.value, field.type);
        value = ConvertValue(ctx, value, field.layout->storage);
        return tir::Evaluate::StoreField(ctx->allocator, value, field);
    }
    return statement;
}

static tir::Value const *LowerCall(UnboxContext *ctx, tir::ValueBuilder const &values, tir::Call const &call)
{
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
    return values.CreateCall(site, std::move(inputs));
}

static tir::Value const *LowerConditional(UnboxContext *ctx, tir::ValueBuilder const &values,
                                          tir::Conditional const &branch)
{
    auto condition = LowerCondition(ctx, branch.condition);
    if (auto *predicate = std::get_if<tir::Condition::Predicate>(&condition.operation);
        predicate != nullptr && predicate->operand->Type()->IsNeverType()) {
        return predicate->operand;
    }
    auto *yes = LowerValue(ctx, branch.consequent);
    auto *no = LowerValue(ctx, branch.alternate);
    auto *result = yes->Type()->IsNeverType() && no->Type()->IsNeverType() ? ctx->checker->GlobalNeverType()
                                                                           : ctx->checker->MaybeUnboxType(branch.type);
    yes = ConvertValue(ctx, yes, result);
    no = ConvertValue(ctx, no, result);
    return values.CreateConditional(condition, yes, no,
                                    condition.NeverCompletes() ? ctx->checker->GlobalNeverType() : result);
}

static tir::Value const *LowerCast(UnboxContext *ctx, tir::ValueBuilder const &values, tir::Cast const &cast,
                                   tir::Value const *operand)
{
    bool const assertion = cast.mode == tir::Cast::Mode::SOURCE_ASSERTION;
    if (assertion && operand->Type()->IsPrimitiveType() && !operand->Type()->IsVoidType()) {
        operand = ConvertValue(ctx, operand, ctx->checker->MaybeBoxType(operand->Type()));
    }
    // A source cast can check undefined or function arity even when
    // both sides erase to the same VM class.
    if (operand->Type()->IsReferenceType() && cast.type->IsReferenceType()) {
        return ReferenceCast(ctx, values, operand, cast.type, cast.mode);
    }
    return ConvertValue(ctx, operand, cast.type);
}

static tir::Value const *LowerArithmetic(UnboxContext *ctx, tir::Value const *value)
{
    // Left-associative operations can form a deep chain with conversions between steps.
    SmallVector<tir::Value const *, 8U> steps;
    for (;;) {
        if (auto *binary = value->GetIf<tir::Arithmetic>()) {
            steps.push_back(value);
            value = binary->left;
        } else if (auto *cast = value->GetIf<tir::Cast>()) {
            steps.push_back(value);
            value = cast->operand;
        } else {
            break;
        }
    }

    auto *result = LowerValue(ctx, value);
    for (size_t i = steps.size(); i > 0; --i) {
        auto *step = steps[i - 1];
        auto values = Values(ctx, step->origin);
        if (auto *cast = step->GetIf<tir::Cast>()) {
            result = LowerCast(ctx, values, *cast, result);
            continue;
        }
        auto const &binary = step->As<tir::Arithmetic>();
        auto *type = ctx->checker->MaybeUnboxType(binary.type);
        auto *left = ConvertValue(ctx, result, type);
        auto *right = ConvertValue(ctx, LowerValue(ctx, binary.right), type);
        result = values.CreateBinary(binary.op, left, right, type);
    }
    return result;
}

static tir::Value const *LowerValue(UnboxContext *ctx, tir::Value const *value)
{
    auto values = Values(ctx, value->origin);
    auto operand = [&](tir::Value const *source, checker::Type const *storage, auto create) {
        auto *input = LowerValue(ctx, source);
        if (input->Type()->IsNeverType()) {
            return input;
        }
        return create(storage == nullptr ? input : ConvertValue(ctx, input, storage));
    };
    auto allocation = [&] {
        auto const &allocations = ctx->varbinder->GetContext()->loweredAllocations;
        auto it = allocations.find(value);
        if (it == allocations.end() || it->second == nullptr || !ctx->resolving.insert(value).second) {
            ctx->checker->LogError(diagnostic::POSTCONDITION_FAILED, {"missing or cyclic typed allocation"},
                                   value->origin->Start());
            return values.CreateTrap();
        }
        auto *result = LowerValue(ctx, it->second);
        ctx->resolving.erase(value);
        return result;
    };
    return value->Visit(
        [&](tir::Sequence const &sequence) {
            tir::Sequence result {ctx->allocator};
            result.code = LowerBlock(ctx, sequence.code, nullptr);
            result.result = LowerValue(ctx, sequence.result);
            return values.CreateSequence(std::move(result));
        },
        [&](tir::LocalRead const &read) {
            auto *slot = read.variable->TsType();
            auto *type = read.refinement == nullptr ? slot : LowerReadType(ctx, read.refinement, slot);
            auto *relation = ctx->checker->Relation();
            if (relation->IsSubtypeOf(slot, ctx->checker->GlobalNeverType())) {
                return values.CreateTrap();
            }
            // A non-null T in an Object slot can still erase to Any. Load the
            // actual register type and check the refinement separately.
            if (slot != type && slot->IsReferenceType() && !relation->IsRuntimeSubtypeOf(type, slot)) {
                return ReferenceCast(ctx, values, values.CreateRead(read.variable), type);
            }
            auto *guard = tir::NeedsReadGuard(relation, slot, type) ? LowerGuard(ctx, slot, type) : nullptr;
            if (value->Type() == type && read.guard == guard) {
                return value;
            }
            return values.CreatePhysicalRead(read.variable, read.refinement == nullptr ? nullptr : type, guard);
        },
        [&](tir::LocalWrite const &write) {
            auto *input = ConvertValue(ctx, LowerValue(ctx, write.value), write.variable->TsType());
            return values.CreateWrite(write.variable, input, write.postfix);
        },
        [&](tir::Field const &field) { return LowerFieldRead(ctx, value->origin, field); },
        [&](tir::ArrayAllocation const &array) {
            auto *length = LowerValue(ctx, array.length);
            auto *element = array.type->IsResizableArrayType() ? ctx->checker->GlobalAnyType()
                                                               : tir::ArrayElementType(ctx->checker, array.type);
            auto *fill = array.fill == nullptr ? nullptr : ConvertValue(ctx, LowerValue(ctx, array.fill), element);
            return values.CreateArray({array.type, length, fill, array.kind});
        },
        [&](tir::ArrayLiteral const &literal) {
            auto *element = tir::ArrayElementType(ctx->checker, literal.type);
            ArenaVector<tir::Value const *> inputs(ctx->allocator->Adapter());
            inputs.reserve(literal.elements.size());
            for (auto *input : literal.elements) {
                inputs.push_back(ConvertValue(ctx, LowerValue(ctx, input), element));
            }
            return values.CreateArrayLiteral(literal.type, std::move(inputs));
        },
        [&](tir::ArrayAccess const &access) { return LowerArrayAccess(ctx, value->origin, access); },
        [&](tir::ArrayCopy const &copy) { return LowerArrayCopy(ctx, value->origin, copy); },
        [&](tir::Arithmetic const &) { return LowerArithmetic(ctx, value); },
        [&](tir::Unary const &unary) {
            return operand(unary.operand, unary.type,
                           [&](auto *input) { return values.CreateUnary(unary.op, input, unary.type); });
        },
        [&](tir::BigIntToDouble const &conversion) {
            return operand(conversion.operand, ctx->checker->GlobalBigIntType(),
                           [&](auto *input) { return values.CreateBigIntToDouble(input); });
        },
        [&](tir::Await const &await) {
            auto *any = ctx->checker->GlobalAnyType();
            return operand(await.operand, any, [&](auto *input) {
                return values.CreateAwait(input, await.type, LowerGuard(ctx, any, await.type));
            });
        },
        [&](tir::InstanceOf const &test) {
            return operand(test.operand, ctx->checker->GlobalAnyType(), [&](auto *input) {
                auto check = checker::GetInstanceofCheck(ctx->checker, test.target);
                return values.CreateInstanceOf(input, test.target, ctx->allocator->New<checker::InstanceofCheck>(check));
            });
        },
        [&](tir::StringConversion const &text) {
            auto *storage = text.parameter->IsAnyType() ? nullptr : text.parameter;
            return operand(text.operand, storage, [&](auto *input) {
                return values.CreateStringConversion(input, text.parameter, HasObjectReceiver(ctx, input->Type()));
            });
        },
        [&](tir::TypeOf const &tag) {
            auto *storage = tag.operand->Type()->IsVoidType() ? ctx->checker->GlobalUndefinedType() : nullptr;
            return operand(tag.operand, storage, [&](auto *input) { return values.CreateTypeOf(input); });
        },
        [&](tir::NonNull const &check) {
            return operand(check.operand, nullptr, [&](auto *input) {
                auto *type = input->Type()->IsVoidType() ? ctx->checker->GlobalUndefinedType() : input->Type();
                return values.CreateNonNull(input, check.type, ctx->checker->Relation()->GetNullishDomain(type));
            });
        },
        [&](tir::Constant const &constant) {
            auto *type = ctx->checker->MaybeUnboxType(constant.type);
            return type == constant.type ? value : values.CreateConstant({type, constant.data});
        },
        [&](tir::StringConcat const &text) {
            auto parts = text.parts;
            auto *type = text.type;
            bool *receivers = nullptr;
            for (size_t i = 0; i < parts.size(); ++i) {
                auto *&part = parts[i];
                part = LowerValue(ctx, part);
                if (part->Type()->IsNeverType()) {
                    type = part->Type();
                } else if (HasObjectReceiver(ctx, part->Type())) {
                    if (receivers == nullptr) {
                        receivers = ctx->allocator->New<bool[]>(parts.size());
                    }
                    receivers[i] = true;
                }
            }
            Span<bool const> calls(receivers, receivers == nullptr ? 0U : parts.size());
            return values.CreateStringConcat({std::move(parts), type, text.operation, calls});
        },
        [&](tir::Cast const &cast) { return LowerCast(ctx, values, cast, LowerValue(ctx, cast.operand)); },
        [&](tir::Conditional const &branch) { return LowerConditional(ctx, values, branch); },
        [&](tir::Call const &call) { return LowerCall(ctx, values, call); },
        [&](tir::ClosureAllocation const &) { return allocation(); },
        [&](tir::ObjectLiteral const &) { return allocation(); }, [&](tir::Trap const &) { return value; },
        // Only LowerEvaluation can choose a default for a destination slot.
        [](tir::DefaultValue const &) -> tir::Value const * { ES2PANDA_UNREACHABLE(); },
        [](tir::UninitializedReference const &) -> tir::Value const * { ES2PANDA_UNREACHABLE(); });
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
        return allocator->New<tir::Switch>(tir::Switch {source.origin, source.target, source.scope, discriminant,
                                                        std::move(cases), source.exhaustive, source.hasBreak});
    }
    if (auto *label = std::get_if<tir::Labelled const *>(&statement)) {
        return allocator->New<tir::Labelled>(
            tir::Labelled {(*label)->origin, (*label)->target, lower((*label)->body), (*label)->hasBreak});
    }
    if (auto *loop = std::get_if<tir::Loop const *>(&statement)) {
        auto const &source = **loop;
        auto condition = source.condition;
        if (condition) {
            condition = LowerCondition(ctx, *condition);
        }
        auto *update = source.update == nullptr ? nullptr : LowerValue(ctx, source.update);
        return allocator->New<tir::Loop>(tir::Loop {source.origin, source.target, source.test, condition,
                                                    lower(source.body), update, source.hasBreak});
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
            tir::Try {source.origin, std::move(body), std::move(handlers), std::move(finalizer), source.path});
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
        auto exit = *ret;
        exit.value = ret->ReplacedOn() == nullptr ? ConvertValue(ctx, value, resultType) : value;
        return exit;
    }
    if (auto *thrown = std::get_if<tir::Throw>(&statement)) {
        auto *type = ctx->checker->GlobalBuiltinThrowableType();
        return tir::Throw {thrown->origin, ConvertValue(ctx, LowerValue(ctx, thrown->value), type)};
    }
    if (auto *init = std::get_if<tir::InitializeField>(&statement)) {
        HandleDeclarationNode(ctx, init->field);
        auto lowered = *init;
        lowered.layout = LowerFieldLayout(ctx, init->field->Key()->Variable());
        auto *slot = init->field->TsType();
        if (init->value != nullptr) {
            auto *value = ConvertValue(ctx, LowerValue(ctx, init->value), slot);
            lowered.value = ConvertValue(ctx, value, lowered.layout->storage);
        } else if (slot->IsReferenceType() && init->field->BasePropertyVar() == nullptr) {
            lowered.value = LowerStorageDefault(ctx, init->field, slot);
        }
        return lowered;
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
        auto *trap = Values(ctx, function).CreateTrap();
        code.statements.emplace_back(tir::Evaluate {trap});
    } else if (existing != bodies.end()) {
        auto *result = function->IsDeclaredAsync() ? checker->GlobalAnyType() : function->Signature()->ReturnType();
        code = LowerBlock(ctx, existing->second->code, result);
    } else {
        return true;
    }

    if (checker->IsAnyError()) {
        return false;
    }
    if (!tir::Body::Publish(context, function, std::move(code))) {
        checker->LogError(diagnostic::POSTCONDITION_FAILED, {"typed function body"}, function->Start());
        return false;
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
