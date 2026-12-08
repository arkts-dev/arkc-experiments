/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_STATEMENT_LABELLED_STATEMENT_H
#define ES2PANDA_IR_STATEMENT_LABELLED_STATEMENT_H

#include "ir/statement.h"
#include "util/ustring.h"

namespace ark::es2panda::checker {
class NodeChecker;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::ir {
class Identifier;
class LoopStatement;

class LabelledStatement final : public Statement {
public:
    explicit LabelledStatement(Identifier *ident, Statement *body)
        : Statement(AstNodeType::LABELLED_STATEMENT), ident_(ident), body_(body)
    {
    }

    // NOTE (csabahurton): these friend relationships can be removed once there are getters for private fields
    friend class checker::NodeChecker;

    Statement *Body()
    {
        return body_;
    }

    const Statement *Body() const
    {
        return body_;
    }

    const Identifier *Ident() const
    {
        return ident_;
    }

    Identifier *Ident()
    {
        return ident_;
    }

    // This label exits the whole labelled region. Its continuation is a physical
    // loop that can change during lowering while the labelled region survives.
    // Switch labels have no continuation. Clones bind their own source syntax.
    LoopStatement const *ContinueTarget() const noexcept
    {
        return continueTarget_;
    }

    void SetContinueTarget(LoopStatement const *target) noexcept
    {
        continueTarget_ = target;
    }

    void TransformChildren(const NodeTransformer &cb) override;

    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] LabelledStatement *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    Identifier *ident_;
    Statement *body_;
    LoopStatement const *continueTarget_ {nullptr};
};

// An explicit label names the labelled region. An unlabelled jump uses the
// closest enclosing statement that admits it.
AstNode const *FindJumpDestination(AstNode const *source, Identifier const *label, bool continues);
}  // namespace ark::es2panda::ir

#endif
