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
#include "checker/signatureMatch.h"
#include "checker/typeContext.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "memberExpression.h"
#include "util/es2pandaMacros.h"

namespace ark::es2panda::ir {
MemberExpression::MemberExpression([[maybe_unused]] Tag const tag, MemberExpression const &other,
                                   ArenaAllocator *allocator)
    : MemberExpression(other)
{
    object_ = other.object_ != nullptr ? other.object_->Clone(allocator, this)->AsExpression() : nullptr;
    property_ = other.property_ != nullptr ? other.property_->Clone(allocator, this)->AsExpression() : nullptr;
    if (other.componentTypeMemberAccessors_.has_value()) {
        auto const &bindings = *other.componentTypeMemberAccessors_;
        componentTypeMemberAccessors_.emplace(bindings.begin(), bindings.end(), allocator->Adapter());
    }
}

checker::ObjectType *MemberExpression::ObjType() const noexcept
{
    return receiverType_ != nullptr && receiverType_->IsObjectType() ? receiverType_->AsObjectType() : nullptr;
}

void MemberExpression::SubstituteAccessTypes(checker::TypeRelation *relation, checker::Substitution const &substitution)
{
    if (receiverType_ != nullptr) {
        receiverType_ = receiverType_->Substitute(relation, &substitution);
    }
    if (uncheckedType_ != nullptr) {
        uncheckedType_ = uncheckedType_->Substitute(relation, &substitution);
    }
    if (accessors_ != nullptr) {
        auto substitute = [&](checker::Signature const *signature) {
            return signature != nullptr ? signature->Substitute(relation, &substitution) : nullptr;
        };
        auto *getter = substitute(accessors_->Getter());
        auto *setter = substitute(accessors_->Setter());
        if (getter != accessors_->Getter() || setter != accessors_->Setter()) {
            accessors_ = receiverType_->Domain().Allocator()->New<checker::AccessorResolution>(getter, setter);
        }
    }
    if (!componentTypeMemberAccessors_.has_value()) {
        return;
    }
    // Checked calls in a moved union operation keep the type arguments of
    // each selected generic alternative.
    for (auto &[type, binding] : *componentTypeMemberAccessors_) {
        type = type->Substitute(relation, &substitution);
        auto *selected = std::get_if<checker::SignatureMatch const *>(&binding);
        if (selected == nullptr) {
            continue;
        }
        auto const &match = **selected;
        auto *allocator = match.source->Domain().Allocator();
        Span<checker::Type *const> arguments;
        if (!match.typeArguments.empty()) {
            auto *types = allocator->New<ArenaVector<checker::Type *>>(allocator->Adapter());
            types->reserve(match.typeArguments.size());
            for (auto *typeArgument : match.typeArguments) {
                types->push_back(typeArgument->Substitute(relation, &substitution));
            }
            arguments = {types->data(), types->size()};
        }
        auto *source = match.source->Substitute(relation, &substitution);
        auto *applied = match.applied->Substitute(relation, &substitution);
        binding = allocator->New<checker::SignatureMatch>(checker::SignatureMatch {source, applied, arguments});
    }
}

bool MemberExpression::IsPrivateReference() const noexcept
{
    return property_->IsIdentifier() && property_->AsIdentifier()->IsPrivateIdent();
}

void MemberExpression::TransformChildren(const NodeTransformer &cb)
{
    if (auto *transformedNode = cb(object_); object_ != transformedNode) {
        object_->SetTransformedNode(transformedNode);
        object_ = transformedNode->AsExpression();
    }

    if (auto *transformedNode = cb(property_); property_ != transformedNode) {
        property_->SetTransformedNode(transformedNode);
        property_ = transformedNode->AsExpression();
    }
}

void MemberExpression::Iterate(const NodeTraverser &cb) const
{
    cb(object_);
    cb(property_);
}

void MemberExpression::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "MemberExpression"},
                 {"object", object_},
                 {"property", property_},
                 {"computed", computed_},
                 {"optional", IsOptional()}});
}

void MemberExpression::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(object_ != nullptr);
    ES2PANDA_ASSERT(property_ != nullptr);

    // A numeric receiver before a dot needs token separation from the member.
    bool const wrapReceiver = object_->IsNumberLiteral() && (MemberExpressionKind::ELEMENT_ACCESS & kind_) == 0U;
    if (wrapReceiver) {
        dumper->Add('(');
    }
    object_->Dump(dumper);
    if (wrapReceiver) {
        dumper->Add(')');
    }
    if (IsOptional()) {
        dumper->Add("?");
        if ((MemberExpressionKind::ELEMENT_ACCESS & kind_) != 0U) {
            dumper->Add(".");
        }
    }
    if ((MemberExpressionKind::ELEMENT_ACCESS & kind_) != 0U) {
        dumper->Add("[");
        property_->Dump(dumper);
        dumper->Add("]");
    } else {
        dumper->Add(".");
        property_->Dump(dumper);
    }
    if ((parent_ != nullptr) && (parent_->IsBlockStatement() || parent_->IsBlockExpression())) {
        dumper->Add(";");
        dumper->Endl();
    }
}

MemberExpression *MemberExpression::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<MemberExpression>(Tag {}, *this, allocator);
    ES2PANDA_ASSERT(clone != nullptr);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}

std::string MemberExpression::ToString() const
{
    auto str1 = object_ != nullptr ? object_->ToString() : std::string {INVALID_EXPRESSION};
    if (str1 == INVALID_EXPRESSION) {
        return str1;
    }

    auto str2 = property_ != nullptr ? property_->ToString() : std::string {INVALID_EXPRESSION};

    if (kind_ == MemberExpressionKind::ELEMENT_ACCESS) {
        return str1 + '[' + str2 + ']';
    }

    if (str2 == INVALID_EXPRESSION) {
        return str1 + str2;
    }

    return str1 + '.' + str2;
}

void MemberExpression::AddComponentTypeMemberAccessor(ArenaAllocator *allocator, checker::Type *type,
                                                      MemberAccessor accessor)
{
    if (!componentTypeMemberAccessors_.has_value()) {
        componentTypeMemberAccessors_.emplace(allocator->Adapter());
    }
    componentTypeMemberAccessors_->emplace_back(type, accessor);
}

MemberExpression::ComponentAccessorView MemberExpression::GetComponentTypeMemberAccessors() const
{
    if (!componentTypeMemberAccessors_.has_value()) {
        return {};
    }
    return {componentTypeMemberAccessors_->data(), componentTypeMemberAccessors_->size()};
}
}  // namespace ark::es2panda::ir
