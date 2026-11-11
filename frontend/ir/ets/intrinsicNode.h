/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_INTRINSIC_NODE_H
#define ES2PANDA_IR_INTRINSIC_NODE_H

#include "ir/expression.h"
#include "ir/visitor/AstVisitor.h"

namespace ark::es2panda::ir {

class IntrinsicInfo;
extern IntrinsicInfo const *GetIntrinsicInfoFor(IntrinsicNode const *node);

class IntrinsicNode final : public Expression {
public:
    IntrinsicNode() = delete;
    ~IntrinsicNode() override = default;

    NO_COPY_SEMANTIC(IntrinsicNode);
    NO_MOVE_SEMANTIC(IntrinsicNode);

    explicit IntrinsicNode(IntrinsicNode const &other, ArenaAllocator *const allocator);
    explicit IntrinsicNode(util::StringView id, ArenaVector<ir::Expression *> &&arguments);

    util::StringView Id() const;
    checker::Type *ExpectedTypeAt(checker::Checker *checker, size_t idx) const;

    ArenaVector<ir::Expression *> const &Arguments() const
    {
        return arguments_;
    }

    ArenaVector<ir::Expression *> &Arguments()
    {
        return arguments_;
    }

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] IntrinsicNode *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    friend IntrinsicInfo const *GetIntrinsicInfoFor(IntrinsicNode const *node);

    IntrinsicInfo const *info_;
    ArenaVector<ir::Expression *> arguments_;
};
}  // namespace ark::es2panda::ir

#endif