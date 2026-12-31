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

#ifndef ES2PANDA_IR_TYPE_REFERENCE_H
#define ES2PANDA_IR_TYPE_REFERENCE_H

#include "ir/typeNode.h"
#include "libarkbase/utils/span.h"

namespace ark::es2panda::ir {

class TypeReference final : public TypeNode {
public:
    using QualifierList = Span<Identifier *const>;

    TypeReference(Identifier *target, TSTypeParameterInstantiation *arguments, ArenaAllocator *allocator,
                  QualifierList qualifiers = {});

    QualifierList Qualifiers() const
    {
        return parts_ != nullptr ? parts_->qualifiers.ToConst() : QualifierList {};
    }

    bool IsQualified() const
    {
        return !Qualifiers().empty();
    }

    Identifier *BaseName()
    {
        return IsQualified() ? parts_->qualifiers[0] : TargetName();
    }

    const Identifier *BaseName() const
    {
        return IsQualified() ? parts_->qualifiers[0] : TargetName();
    }

    Identifier *TargetName()
    {
        return target_;
    }

    const Identifier *TargetName() const
    {
        return target_;
    }

    TSTypeParameterInstantiation *TypeArguments()
    {
        return parts_ != nullptr ? parts_->arguments : nullptr;
    }

    const TSTypeParameterInstantiation *TypeArguments() const
    {
        return parts_ != nullptr ? parts_->arguments : nullptr;
    }

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] TypeReference *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    // A simple name has neither a qualifier list nor type arguments.
    struct Parts {
        Span<Identifier *> qualifiers {};
        TSTypeParameterInstantiation *arguments {};
    };
    EPtr<Identifier> target_;
    EPtr<Parts> parts_ {};
};
}  // namespace ark::es2panda::ir

#endif
