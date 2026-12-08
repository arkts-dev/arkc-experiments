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

#ifndef ES2PANDA_IR_STATEMENT_H_CONTINUE_STATEMENT_H
#define ES2PANDA_IR_STATEMENT_H_CONTINUE_STATEMENT_H

#include "ir/statement.h"

namespace ark::es2panda::compiler {
class AstCompiler;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::ir {
class Identifier;

class ContinueStatement final : public Statement {
public:
    ~ContinueStatement() override = default;

    NO_COPY_SEMANTIC(ContinueStatement);
    NO_MOVE_SEMANTIC(ContinueStatement);

    explicit ContinueStatement() : Statement(AstNodeType::CONTINUE_STATEMENT) {}
    explicit ContinueStatement(Identifier *ident) : Statement(AstNodeType::CONTINUE_STATEMENT), ident_(ident) {}

    [[nodiscard]] const Identifier *Ident() const noexcept
    {
        return ident_;
    }

    Identifier *Ident() noexcept
    {
        return ident_;
    }

    [[nodiscard]] AstNode const *Target() const;

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] ContinueStatement *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    Identifier *ident_ {};
};
}  // namespace ark::es2panda::ir

#endif
