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
#include "checker/signatureRelations.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/base/memberAccess.h"
#include "compiler/tir/call.h"
#include "compiler/tir/value.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "public/public.h"
#include "varbinder/variable.h"

namespace ark::es2panda::tir {

checker::Signature const *PrependParameters(checker::Signature const *source,
                                            Span<varbinder::LocalVariable *const> parameters)
{
    auto *allocator = source->Domain().Allocator();
    checker::SignatureInfo info(source->GetSignatureInfo());
    // The projected header already contains the implicit parameters.
    info.kind = nullptr;
    info.minArgCount += parameters.Size();
    auto const offset = static_cast<size_t>(source->IsExtensionFunction());
    info.params.insert(info.params.begin() + offset, parameters.Size(), nullptr);
    for (size_t i = 0; i < parameters.Size(); ++i) {
        info.params[i + offset] = allocator->New<checker::SignatureParameter>(parameters[i]);
    }
    auto *function = source->HasFunction() ? source->Function() : nullptr;
    return allocator->New<checker::Signature>(&info, source->ReturnType(), function, source->Flags(), source->Owner(),
                                              source->OwnerVar());
}

checker::Signature const *EntryLayout::Apply(checker::Signature const *signature) const
{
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

checker::Signature const *ProjectCallTarget(public_lib::Context *ctx, ir::AstNode const *origin,
                                            checker::Signature const *source)
{
    if (!source->HasFunction() || (source->Kind() == nullptr && ctx->entryLayouts.empty())) {
        return source;
    }
    auto it = ctx->entryLayouts.find(source->Function());
    if (it == ctx->entryLayouts.end()) {
        if (source->Kind() == nullptr) {
            return source;
        }
    } else {
        auto const required = source->Kind() == nullptr ? 0U : source->Kind()->implicitArguments;
        if (it->second->leading.size() == required) {
            return it->second->Apply(source);
        }
    }
    ctx->GetChecker()->LogError(diagnostic::POSTCONDITION_FAILED, {"projected source call"}, origin->Start());
    return nullptr;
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

bool CallSite::IsPrimitiveCast() const
{
    if (kind != Kind::STATIC || !target->HasFunction() || target->ArgCount() != 1 || target->HasRestParameter() ||
        !target->Params().front()->TsType()->IsPrimitiveType() || target->Owner() == nullptr ||
        !target->Owner()->IsBoxedPrimitive() || target->Function()->Id() == nullptr) {
        return false;
    }
    using compiler::Signatures;
    auto name = target->Function()->Id()->Name();
    return name == Signatures::BYTE_CAST || name == Signatures::SHORT_CAST || name == Signatures::INT_CAST ||
           name == Signatures::LONG_CAST || name == Signatures::FLOAT_CAST || name == Signatures::DOUBLE_CAST ||
           name == Signatures::CHAR_CAST;
}

SourceCall SourceCall::From(ir::CallExpression const *expr)
{
    using Kind = CallSite::Kind;
    auto *signature = expr->Signature();
    auto *callee = expr->Callee();
    ES2PANDA_ASSERT(signature != nullptr && !callee->TsType()->IsArrowType());
    auto build = [expr, signature](Kind kind, ir::Expression const *object = nullptr,
                                   checker::Type const *objectType = nullptr) {
        return SourceCall {{kind, expr, expr->TsType(), signature, expr->UncheckedType()}, Operands(expr->Arguments()),
                           object, objectType};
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

checker::Type const *CallSite::ParameterType(size_t index) const
{
    return checker::RuntimeParameterType(target, index);
}

}  // namespace ark::es2panda::tir
