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

namespace ark::es2panda::ir {

class TypeReference final : public TypeNode {
public:
    explicit TypeReference(ir::TypeReferencePart *part, ArenaAllocator *const allocator)
        : TypeNode(AstNodeType::TYPE_REFERENCE, allocator), part_(part)
    {
    }

    ir::TypeReferencePart *Part()
    {
        return GetHistoryNodeAs<TypeReference>()->part_;
    }

    ir::TypeReferencePart *Part() const
    {
        return GetHistoryNodeAs<TypeReference>()->part_;
    }

    void SetPart(TypeReferencePart *part);

    ir::Identifier *BaseName() const;

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    checker::Type *GetType([[maybe_unused]] checker::Checker *checker) override;
    checker::Type *HandleTypeRefAnnotations(checker::Checker *checker, checker::Type *originalType);

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] TypeReference *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    friend class SizeOfNodeTest;

    ir::TypeReferencePart *part_;
};
}  // namespace ark::es2panda::ir

#endif
