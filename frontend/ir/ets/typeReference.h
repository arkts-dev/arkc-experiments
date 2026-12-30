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
        return qualifiers_ != nullptr ? qualifiers_->ToConst() : QualifierList {};
    }

    bool IsQualified() const
    {
        return qualifiers_ != nullptr;
    }

    Identifier *BaseName()
    {
        return IsQualified() ? (*qualifiers_)[0] : TargetName();
    }

    const Identifier *BaseName() const
    {
        return IsQualified() ? (*qualifiers_)[0] : TargetName();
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
        return arguments_;
    }

    const TSTypeParameterInstantiation *TypeArguments() const
    {
        return arguments_;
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
    // The common case stores only the target. A qualified reference owns an
    // exact list of the preceding identifiers in source order.
    EPtr<Span<Identifier *>> qualifiers_ {};
    EPtr<Identifier> target_;
    EPtr<TSTypeParameterInstantiation> arguments_;
};
}  // namespace ark::es2panda::ir

#endif
