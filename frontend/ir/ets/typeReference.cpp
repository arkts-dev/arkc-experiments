/*
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include "ir/ets/typeReference.h"

#include "ir/astDump.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsTypeParameterInstantiation.h"

#include <algorithm>

namespace ark::es2panda::ir {

TypeReference::TypeReference(Identifier *target, TSTypeParameterInstantiation *arguments, ArenaAllocator *allocator,
                             QualifierList qualifiers)
    : TypeNode(AstNodeType::TYPE_REFERENCE, allocator),
      target_(target),
      suffix_(qualifiers.empty() ? Suffix(arguments) : Suffix(allocator->New<QualifiedName>()))
{
    ES2PANDA_ASSERT(target != nullptr);
    if (!qualifiers.empty()) {
        QualifiedField::Set(true, &bitFields_);
        auto *slots = allocator->New<Identifier *[]>(qualifiers.size());
        std::copy(qualifiers.begin(), qualifiers.end(), slots);
        suffix_.qualified->qualifiers = Span<Identifier *>(slots, qualifiers.size());
        suffix_.qualified->arguments = arguments;
    }
}

void TypeReference::TransformChildren(const NodeTransformer &cb)
{
    auto transform = [this, &cb](auto &slot) {
        if (auto *replacement = cb(slot); replacement != slot) {
            slot->SetTransformedNode(replacement);
            ReplaceChild(slot, replacement->AsIdentifier());
        }
    };
    if (IsQualified()) {
        for (auto *&id : suffix_.qualified->qualifiers) {
            transform(id);
        }
    }
    transform(target_);
    if (auto *arguments = TypeArguments()) {
        if (auto *replacement = cb(arguments); replacement != arguments) {
            arguments->SetTransformedNode(replacement);
            ReplaceChild(ArgumentSlot(), replacement->AsTSTypeParameterInstantiation());
        }
    }
    TransformAnnotations(cb);
}

void TypeReference::Iterate(const NodeTraverser &cb) const
{
    for (auto *id : Qualifiers()) {
        cb(id);
    }
    cb(target_);
    if (auto *arguments = AsMutable()->AsTypeReference()->TypeArguments()) {
        cb(arguments);
    }
    IterateAnnotations(cb);
}

void TypeReference::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TypeReference"},
                 {"qualifiers", AstDumper::Optional(Qualifiers())},
                 {"name", TargetName()},
                 {"readonly", AstDumper::Optional(HasAnyModifier(ModifierFlags::READONLY_PARAMETER))},
                 {"typeArguments", AstDumper::Optional(TypeArguments())},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void TypeReference::Dump(ir::SrcDumper *dumper) const
{
    if (HasAnyModifier(ModifierFlags::READONLY_PARAMETER)) {
        dumper->Add("readonly ");
    }
    DumpAnnotations(dumper);
    for (auto *id : Qualifiers()) {
        id->Dump(dumper);
        dumper->Add(".");
    }
    target_->Dump(dumper);
    if (auto *arguments = TypeArguments()) {
        arguments->Dump(dumper);
    }
}

TypeReference *TypeReference::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *name = target_->Clone(allocator, nullptr);
    auto *arguments = TypeArguments();
    if (arguments != nullptr) {
        arguments = arguments->Clone(allocator, nullptr)->AsTSTypeParameterInstantiation();
    }
    auto *clone = allocator->New<TypeReference>(name, arguments, allocator, Qualifiers());
    ES2PANDA_ASSERT(clone != nullptr);
    if (IsQualified()) {
        for (auto *&id : clone->suffix_.qualified->qualifiers) {
            id = id->Clone(allocator, clone);
        }
    }
    name->SetParent(clone);
    if (arguments != nullptr) {
        arguments->SetParent(clone);
    }
    clone->SetParent(parent);
    clone->SetRange(Range());
    clone->AddModifiers(Modifiers());
    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }
    return clone;
}

}  // namespace ark::es2panda::ir
