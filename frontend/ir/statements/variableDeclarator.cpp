/**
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

#include "ir/typeNode.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/srcDump.h"
#include "variableDeclarator.h"

namespace ark::es2panda::ir {
TypeNode *VariableDeclarator::TakeTypeAnnotation() noexcept
{
    TypeNode *type = annotation_;
    DetachChild(annotation_);
    annotation_ = nullptr;
    return type;
}

void VariableDeclarator::TransformChildren(const NodeTransformer &cb)
{
    if (auto *id = cb(id_); id_ != id) {
        id_->SetTransformedNode(id);
        ReplaceChild(id_, id->AsExpression());
    }
    if (annotation_ != nullptr) {
        if (auto *type = cb(annotation_); type != annotation_) {
            annotation_->SetTransformedNode(type);
            ReplaceChild(annotation_, type->AsExpression()->AsTypeNode());
        }
    }
    if (init_ != nullptr) {
        if (auto *init = cb(init_); init != init_) {
            init_->SetTransformedNode(init);
            SetInit(init->AsExpression());
        }
    }
}

void VariableDeclarator::Iterate(const NodeTraverser &cb) const
{
    cb(id_);
    if (annotation_ != nullptr) {
        cb(annotation_);
    }
    if (init_ != nullptr) {
        cb(init_);
    }
}

void VariableDeclarator::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "VariableDeclarator"},
                 {"id", id_},
                 {"typeAnnotation", AstDumper::Optional(annotation_)},
                 {"init", AstDumper::Nullish(init_)}});
}

void VariableDeclarator::Dump(ir::SrcDumper *dumper) const
{
    if (id_ != nullptr) {
        id_->Dump(dumper);
        if (id_->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
            dumper->Add("?");
        }
        if (annotation_ != nullptr) {
            dumper->Add(": ");
            annotation_->Dump(dumper);
        }
    }
    if (init_ != nullptr) {
        dumper->Add(" = ");
        init_->Dump(dumper);
    }
}

VariableDeclarator *VariableDeclarator::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const id = id_ != nullptr ? id_->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const init = init_ != nullptr ? init_->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *type = annotation_ != nullptr ? annotation_->Clone(allocator, nullptr) : nullptr;
    auto *const clone = allocator->New<VariableDeclarator>(id, init, type);
    ES2PANDA_ASSERT(clone != nullptr);

    if (id != nullptr) {
        id->SetParent(clone);
    }

    if (type != nullptr) {
        type->SetParent(clone);
    }
    if (init != nullptr) {
        init->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(range_.GetRange());
    return clone;
}

}  // namespace ark::es2panda::ir
