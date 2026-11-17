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

#include "ir/astNode.h"
#include "tsTypeParameter.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "ir/expressions/identifier.h"

namespace ark::es2panda::ir {

void TSTypeParameter::SetConstraint(TypeNode *constraint)
{
    this->AsMutable<TSTypeParameter>()->constraint_ = constraint;
}

void TSTypeParameter::SetDefaultType(TypeNode *defaultType)
{
    this->AsMutable<TSTypeParameter>()->defaultType_ = defaultType;
}

void TSTypeParameter::SetName(Identifier *name)
{
    this->AsMutable<TSTypeParameter>()->name_ = name;
}

TSTypeParameter *TSTypeParameter::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *clonedName = Name()->Clone(allocator, nullptr)->AsIdentifier();
    auto *clonedConstraint = Constraint() != nullptr ? Constraint()->Clone(allocator, nullptr)->AsTypeNode() : nullptr;
    auto *clonedDefaultType =
        DefaultType() != nullptr ? DefaultType()->Clone(allocator, nullptr)->AsTypeNode() : nullptr;

    auto *clone =
        allocator->New<TSTypeParameter>(clonedName, clonedConstraint, clonedDefaultType, Modifiers(), allocator);

    clonedName->SetParent(clone);
    if (clonedConstraint != nullptr) {
        clonedConstraint->SetParent(clone);
    }
    if (clonedDefaultType != nullptr) {
        clonedDefaultType->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    return clone;
}

void TSTypeParameter::TransformChildren(const NodeTransformer &cb)
{
    auto const name = Name();
    if (auto *transformedNode = cb(name); name != transformedNode) {
        name->SetTransformedNode(transformedNode);
        SetName(transformedNode->AsIdentifier());
    }

    auto const constraint = Constraint();
    if (constraint != nullptr) {
        if (auto *transformedNode = cb(constraint); constraint != transformedNode) {
            constraint->SetTransformedNode(transformedNode);
            SetConstraint(static_cast<TypeNode *>(transformedNode));
        }
    }

    auto const defaultType = DefaultType();
    if (defaultType != nullptr) {
        if (auto *transformedNode = cb(defaultType); defaultType != transformedNode) {
            defaultType->SetTransformedNode(transformedNode);
            SetDefaultType(static_cast<TypeNode *>(transformedNode));
        }
    }

    TransformAnnotations(cb);
}

void TSTypeParameter::Iterate(const NodeTraverser &cb) const
{
    auto const name = AsMutable<TSTypeParameter>()->name_;
    cb(name);

    auto const constraint = AsMutable<TSTypeParameter>()->constraint_;
    if (constraint != nullptr) {
        cb(constraint);
    }

    auto const defaultType = AsMutable<TSTypeParameter>()->defaultType_;
    if (defaultType != nullptr) {
        cb(defaultType);
    }

    IterateAnnotations(cb);
}

void TSTypeParameter::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TSTypeParameter"},
                 {"name", Name()},
                 {"constraint", AstDumper::Optional(Constraint())},
                 {"default", AstDumper::Optional(DefaultType())},
                 {"in", AstDumper::Optional(HasAnyModifier(ir::ModifierFlags::IN))},
                 {"out", AstDumper::Optional(HasAnyModifier(ir::ModifierFlags::OUT))},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void TSTypeParameter::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    if (HasAnyModifier(ir::ModifierFlags::IN)) {
        dumper->Add("in ");
    }
    if (HasAnyModifier(ir::ModifierFlags::OUT)) {
        dumper->Add("out ");
    }

    Name()->Dump(dumper);

    if (Constraint() != nullptr) {
        dumper->Add(" extends ");
        Constraint()->Dump(dumper);
    }
    if (DefaultType() != nullptr) {
        dumper->Add(" = ");
        DefaultType()->Dump(dumper);
    }
}

}  // namespace ark::es2panda::ir
