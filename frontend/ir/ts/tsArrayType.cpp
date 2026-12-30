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

#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/base/classProperty.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "tsArrayType.h"

namespace ark::es2panda::ir {
bool TSArrayType::IsAnnotationField() const
{
    auto *field = Parent();
    return field != nullptr && field->IsClassProperty() && field->AsClassProperty()->TypeAnnotation() == this &&
           field->Parent() != nullptr && field->Parent()->IsAnnotationDeclaration();
}

void TSArrayType::TransformChildren(const NodeTransformer &cb)
{
    if (auto *transformedNode = cb(elementType_); elementType_ != transformedNode) {
        elementType_->SetTransformedNode(transformedNode);
        elementType_ = static_cast<TypeNode *>(transformedNode);
    }

    TransformAnnotations(cb);
}

void TSArrayType::Iterate(const NodeTraverser &cb) const
{
    cb(elementType_);
    IterateAnnotations(cb);
}

void TSArrayType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TSArrayType"},
                 {"elementType", elementType_},
                 {"readonly", AstDumper::Optional(HasAnyModifier(ModifierFlags::READONLY_PARAMETER))},
                 {"annotations", Annotations()}});
}

static bool NeedsElementParentheses(const TypeNode *element)
{
    if (element->IsUnionType() || element->HasAnyModifier(ModifierFlags::READONLY_PARAMETER)) {
        return true;
    }
    // Without parentheses, readonly[] denotes a read-only empty tuple.
    if (!element->IsTypeReference()) {
        return false;
    }
    auto *ref = element->AsTypeReference();
    return !ref->IsQualified() && ref->TypeArguments() == nullptr && ref->TargetName()->Name().Is("readonly");
}

void TSArrayType::Dump(ir::SrcDumper *dumper) const
{
    if (HasAnyModifier(ModifierFlags::READONLY_PARAMETER)) {
        dumper->Add("readonly ");
    }
    DumpAnnotations(dumper);
    ES2PANDA_ASSERT(elementType_);
    const bool wrap = NeedsElementParentheses(elementType_);
    if (wrap) {
        dumper->Add("(");
    }

    elementType_->Dump(dumper);

    if (wrap) {
        dumper->Add(")");
    }
    dumper->Add("[]");
}

TSArrayType *TSArrayType::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const elementTypeClone = elementType_ != nullptr ? elementType_->Clone(allocator, nullptr) : nullptr;
    auto *const clone = allocator->New<TSArrayType>(elementTypeClone, allocator);
    ES2PANDA_ASSERT(clone != nullptr);

    clone->AddModifiers(Modifiers());

    if (elementTypeClone != nullptr) {
        elementTypeClone->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    clone->SetRange(range_.GetRange());
    return clone;
}
}  // namespace ark::es2panda::ir
