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

#ifndef ES2PANDA_IR_NULLISH_TYPES_H
#define ES2PANDA_IR_NULLISH_TYPES_H

#include "ir/typeNode.h"

namespace ark::es2panda::ir {

class NullType final : public TypeNode {
public:
    explicit NullType(ArenaAllocator *const allocator) : TypeNode(AstNodeType::NULL_TYPE, allocator) {}

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    checker::Type *GetType([[maybe_unused]] checker::Checker *checker) override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }
    [[nodiscard]] NullType *Clone(ArenaAllocator *allocator, AstNode *parent) override;
};

class UndefinedType final : public TypeNode {
public:
    explicit UndefinedType(ArenaAllocator *const allocator) : TypeNode(AstNodeType::UNDEFINED_TYPE, allocator) {}

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    checker::Type *GetType([[maybe_unused]] checker::Checker *checker) override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }
    [[nodiscard]] UndefinedType *Clone(ArenaAllocator *allocator, AstNode *parent) override;
};

}  // namespace ark::es2panda::ir

#endif
