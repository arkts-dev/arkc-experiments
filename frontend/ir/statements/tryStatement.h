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

#ifndef ES2PANDA_IR_STATEMENT_TRY_STATEMENT_H
#define ES2PANDA_IR_STATEMENT_TRY_STATEMENT_H

#include "ir/statement.h"

#include <utility>

namespace ark::es2panda::ir {
class BlockStatement;
class CatchClause;

class TryStatement final : public Statement {
public:
    explicit TryStatement(BlockStatement *block, ArenaVector<CatchClause *> &&catchClauses, BlockStatement *finalizer)
        : Statement(AstNodeType::TRY_STATEMENT), block_(block), catchClauses_(std::move(catchClauses)), finalizer_(finalizer)
    {
    }

    explicit TryStatement(TryStatement const &other, ArenaAllocator *allocator);

    BlockStatement *FinallyBlock() const
    {
        return finalizer_;
    }

    void SetFinallyBlock(BlockStatement *finallyBlock);

    BlockStatement *Block() const
    {
        return block_;
    }

    void SetBlock(BlockStatement *block);

    [[nodiscard]] bool HasFinalizer() const noexcept
    {
        return finalizer_ != nullptr;
    }

    bool HasDefaultCatchClause() const;

    const ArenaVector<CatchClause *> &CatchClauses() const
    {
        return catchClauses_;
    }

    void SetCatchClauses(ArenaVector<CatchClause *> &&catchClausesList);

    bool FinallyCanCompleteNormally() const
    {
        return finallyCanCompleteNormally_;
    }

    void SetFinallyCanCompleteNormally(bool finallyCanCompleteNormally)
    {
        finallyCanCompleteNormally_ = finallyCanCompleteNormally;
    }

    void TransformChildren(const NodeTransformer &cb) override;

    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] TryStatement *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    BlockStatement *block_;
    ArenaVector<CatchClause *> catchClauses_;
    BlockStatement *finalizer_;
    bool finallyCanCompleteNormally_ {};
};
}  // namespace ark::es2panda::ir

#endif
