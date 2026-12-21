/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/base/lreference.h"
#include "compiler/tir/call.h"
#include "compiler/tir/value.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/ts/tsAsExpression.h"
#include "public/public.h"
#include "varbinder/variable.h"

namespace ark::es2panda::tir {

checker::Signature const *PrependParameters(checker::Signature const *source,
                                            Span<varbinder::LocalVariable *const> parameters)
{
    auto *allocator = source->Domain().Allocator();
    auto *info = allocator->New<checker::SignatureInfo>(source->GetSignatureInfo());
    info->minArgCount += parameters.Size();
    info->params.insert(info->params.begin(), parameters.Size(), nullptr);
    for (size_t i = 0; i < parameters.Size(); ++i) {
        info->params[i] = allocator->New<checker::SignatureParameter>(parameters[i]);
    }
    auto *function = source->HasFunction() ? source->Function() : nullptr;
    return allocator->New<checker::Signature>(info, source->ReturnType(), function, source->Flags(), source->Owner(),
                                              source->OwnerVar());
}

checker::Type *EntryLayout::CallbackSlot(size_t index) const
{
    for (auto [argument, physical] : callbacks) {
        if (index == argument) {
            return physical;
        }
    }
    return nullptr;
}

checker::Signature const *EntryLayout::Apply(checker::Signature const *signature) const
{
    if (!callbacks.empty()) {
        signature = signature->MapTypes(
            [&](checker::Type *type, size_t index) {
                auto *physical = CallbackSlot(index);
                return physical != nullptr ? physical : type;
            },
            [](checker::Type *type) { return type; });
    }
    return leading.empty() ? signature : PrependParameters(signature, {leading.data(), leading.size()});
}

checker::ObjectType *InvocationInterface(checker::Checker *checker, size_t arity)
{
    auto *type = checker->GetGlobalTypesHolder()->GlobalFunctionBuiltinType(arity)->AsObjectType();
    ArenaVector<checker::Type *> arguments(type->TypeArguments().size(), checker->GlobalAnyType(),
                                           checker->Allocator()->Adapter());
    return type->SubstituteArguments(checker->Relation(), arguments);
}

checker::Signature const *InvocationEntry(checker::Checker *checker, size_t arity)
{
    auto *owner = InvocationInterface(checker, arity);
    auto *method = owner->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, "invoke");
    auto const &entries = checker->GetTypeOfVariable(method)->AsMethodType()->CallSignatures();
    ES2PANDA_ASSERT(entries.size() == 1U);
    auto *entry = entries.front();
    ES2PANDA_ASSERT(entry->ReturnType()->IsAnyType());
    return entry;
}

checker::Signature const *PrimitiveEntry(checker::Checker *checker, ir::CallExpression const *call)
{
    auto *target = call->Signature();
    if (target == nullptr || !call->Arguments().empty() || !call->Callee()->IsMemberExpression() ||
        target->HasSignatureFlag(checker::SignatureFlags::STATIC) || target->ArgCount() != 0 ||
        target->HasRestParameter() || target->Owner() == nullptr || !target->Owner()->IsBoxedPrimitive()) {
        return nullptr;
    }
    auto *member = call->Callee()->AsMemberExpression();
    auto *owner = target->Owner();
    if (member->Kind() != ir::MemberExpressionKind::PROPERTY_ACCESS || !member->Property()->IsIdentifier() ||
        member->Object()->TsType() != owner) {
        return nullptr;
    }
    auto *group = owner->GetOwnProperty(checker, checker::PropertyType::STATIC_METHOD,
                                        member->Property()->AsIdentifier()->Name());
    if (group == nullptr) {
        return nullptr;
    }
    auto *relation = checker->Relation();
    for (auto *entry : group->TsType()->AsMethodType()->CallSignatures()) {
        if (entry->ArgCount() == 1 && !entry->HasRestParameter() &&
            relation->IsIdenticalTo(entry->Params()[0]->TsType(), owner) &&
            relation->IsIdenticalTo(entry->ReturnType(), call->TsType())) {
            return entry;
        }
    }
    return nullptr;
}

checker::Signature const *ProjectSourceCall(public_lib::Context *ctx, ir::CallExpression const *call)
{
    auto *source = call->Signature();
    if (source == nullptr || ctx->entryLayouts.empty() || !source->HasFunction()) {
        return source;
    }
    auto it = ctx->entryLayouts.find(source->Function());
    if (it == ctx->entryLayouts.end()) {
        return source;
    }
    // Calls requiring additional operands must already be typed. A checked
    // call can still await closure conversion when first building its body.
    auto const &layout = *it->second;
    if (!layout.leading.empty()) {
        return nullptr;
    }
    for (auto [index, slot] : layout.callbacks) {
        if (index >= call->Arguments().size()) {
            return nullptr;
        }
        auto *arg = call->Arguments()[index];
        if (arg == nullptr || !arg->IsNewClassInstanceExpression()) {
            return nullptr;
        }
        auto *type = arg->AsNewClassInstanceExpression()->GetTypeRef()->TsType();
        if (type == nullptr || !ctx->GetChecker()->Relation()->IsRuntimeSubtypeOf(type, slot)) {
            return nullptr;
        }
    }
    return layout.Apply(source);
}

static CallSite::Kind AccessorDispatch(ir::Expression const *access, checker::Signature const *target)
{
    if (target->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
        return CallSite::Kind::STATIC;
    }
    ES2PANDA_ASSERT(access->IsMemberExpression());
    return access->AsMemberExpression()->Object()->IsSuperExpression() ? CallSite::Kind::DIRECT
                                                                       : CallSite::Kind::VIRTUAL;
}

CallSite AccessorCall::SetterSite(ir::Expression const *access, ir::AstNode const *origin,
                                  checker::Signature const *target, checker::Type const *assignmentType)
{
    return {AccessorDispatch(access, target), origin, target->ReturnType(), target, nullptr, assignmentType};
}

AccessorCall::AccessorCall(ir::Expression const *access, checker::Signature const *target,
                           ir::AssignmentExpression const *assignment)
    : site_(assignment != nullptr ? SetterSite(access, assignment, target, assignment->TsType())
                                  : CallSite {AccessorDispatch(access, target), access, access->TsType(), target}),
      member_(access->IsMemberExpression() ? access->AsMemberExpression() : nullptr)
{
    if (member_ != nullptr && assignment == nullptr) {
        site_.unchecked = member_->UncheckedType();
    }
    auto *object = member_ != nullptr ? member_->Object() : nullptr;
    // Extensions receive the object as an argument. An indexer receives
    // the key before a stored value. A static enum indexer has no receiver.
    if (target->IsExtensionAccessor()) {
        arguments_[count_++] = object;
    } else if (member_ != nullptr && member_->IsComputed()) {
        arguments_[count_++] = member_->Property();
    }
    if (assignment != nullptr) {
        arguments_[count_++] = assignment->Right();
    }
    ES2PANDA_ASSERT(count_ == site_.ParameterCount());
}

SourceCall AccessorCall::View() const
{
    auto *receiver = site_.HasReceiver() ? member_->Object() : nullptr;
    auto *receiverType = site_.HasReceiver() ? compiler::GetMemberReceiverType(member_) : nullptr;
    return {site_, {arguments_.data(), count_}, receiver, receiverType};
}

SourceCall SourceCall::From(ir::CallExpression const *expr)
{
    using Kind = CallSite::Kind;
    auto *signature = expr->Signature();
    auto *callee = expr->Callee();
    ES2PANDA_ASSERT(signature != nullptr && !callee->TsType()->IsArrowType());
    auto build = [expr, signature](Kind kind, ir::Expression const *receiver = nullptr,
                                   checker::Type const *receiverType = nullptr) {
        return SourceCall {{kind, expr, expr->TsType(), signature, expr->UncheckedType()}, Operands(expr->Arguments()),
                           receiver, receiverType};
    };
    if (signature->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
        return build(Kind::STATIC);
    }
    if (callee->IsIdentifier()) {
        return build(Kind::VIRTUAL);
    }
    if (callee->IsMemberExpression()) {
        auto *member = callee->AsMemberExpression();
        auto *receiver = member->Object();
        return build(receiver->IsSuperExpression() ? Kind::DIRECT : Kind::VIRTUAL, receiver,
                     compiler::GetMemberReceiverType(member));
    }
    if (callee->IsIntrinsicNode()) {
        auto *ref = callee->AsIntrinsicNode();
        ES2PANDA_ASSERT(ref->Id() == "directmethod" || ref->Id() == "virtualmethod");
        return build(ref->Id() == "directmethod" ? Kind::DIRECT : Kind::VIRTUAL, ref->Arguments()[2],
                     ref->Arguments()[0]->TsType());
    }
    ES2PANDA_ASSERT(expr->IsConstructorCall());
    return build(Kind::DIRECT, callee, callee->TsType());
}

size_t CallSite::ParameterCount() const
{
    return checker::RuntimeParameterCount(target);
}

Parameter CallSite::ParameterAt(size_t index) const
{
    auto *declaration = target->HasFunction() ? target->Function()->Signature() : target;
    return {checker::RuntimeParameterType(target, index), checker::RuntimeParameterType(declaration, index)};
}

Argument SourceCall::ArgumentAt(size_t index) const
{
    auto *target = invocation != nullptr ? invocation->source : site.target;
    // The logical slots of a function call are erased before FunctionN
    // packs them. An ordinary method retains its applied parameter types.
    auto *element = invocation != nullptr && invocation->array != nullptr
                        ? invocation->array->AsArrayType()->ElementType()
                        : nullptr;
    auto [type, storage] = element != nullptr ? Parameter {element, element} : site.ParameterAt(index);
    auto fixed = invocation != nullptr ? target->FixedParameterCount() : target->ArgCount();
    if (index < fixed) {
        if (index >= arguments.Size() || arguments[index] == nullptr) {
            return {Argument::Omitted {}, type, storage};
        }
        return {arguments[index], type, storage};
    }

    auto rest = index < arguments.Size() ? arguments.SubSpan(index) : Operands {};
    if (!rest.Empty()) {
        auto *first = rest[0];
        if (first->IsTSAsExpression()) {
            first = first->AsTSAsExpression()->Expr();
        }
        if (first->IsSpreadElement()) {
            ES2PANDA_ASSERT(rest.Size() == 1U);
            return {first->AsSpreadElement()->Argument(), type, storage};
        }
    }
    return {rest, invocation != nullptr ? invocation->array : target->RestContainer(), storage};
}

}  // namespace ark::es2panda::tir
