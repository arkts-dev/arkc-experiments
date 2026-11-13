/**
 * Copyright (c) 2023-2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_TUPLE_H
#define ES2PANDA_IR_TUPLE_H

#include "ir/typeNode.h"

namespace ark::es2panda::ir {

class Tuple final : public TypeNode {
public:
    using TupleSizeType = std::size_t;

    explicit Tuple(ArenaAllocator *const allocator)
        : TypeNode(AstNodeType::TUPLE, allocator), typeAnnotationList_(allocator->Adapter())
    {
    }

    explicit Tuple(ArenaAllocator *const allocator, const TupleSizeType size)
        : TypeNode(AstNodeType::TUPLE, allocator), typeAnnotationList_(allocator->Adapter()), size_(size)
    {
    }
    explicit Tuple(const ArenaVector<ir::TypeNode *> &typeList, ArenaAllocator *const allocator)
        : TypeNode(AstNodeType::TUPLE, allocator), typeAnnotationList_(typeList), size_(typeList.size())
    {
    }

    [[nodiscard]] TupleSizeType GetTupleSize() const
    {
        return size_;
    }

    [[nodiscard]] ArenaVector<ir::TypeNode *> &GetTupleTypeAnnotationsList()
    {
        return typeAnnotationList_;
    }

    [[nodiscard]] const ArenaVector<ir::TypeNode *> &GetTupleTypeAnnotationsList() const noexcept
    {
        return typeAnnotationList_;
    }

    void SetTypeAnnotationsList(ArenaVector<TypeNode *> &&typeNodeList)
    {
        typeAnnotationList_ = std::move(typeNodeList);
    }

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] Tuple *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    ArenaVector<TypeNode *> typeAnnotationList_;
    TupleSizeType size_ {0};
};

}  // namespace ark::es2panda::ir

#endif /* ES2PANDA_IR_TUPLE_H */
