/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_TS_AS_EXPRESSION_H
#define ES2PANDA_IR_TS_AS_EXPRESSION_H

#include "ir/astDump.h"
#include "ir/srcDump.h"
#include "ir/expression.h"
namespace ark::es2panda::ir {
class TSAsExpression final : public Annotated<Expression> {
public:
    TSAsExpression() = delete;
    ~TSAsExpression() override = default;

    NO_COPY_SEMANTIC(TSAsExpression);
    NO_MOVE_SEMANTIC(TSAsExpression);

    explicit TSAsExpression(Expression *expression, TypeNode *typeAnnotation, bool isConst)
        : Annotated<Expression>(AstNodeType::TS_AS_EXPRESSION, typeAnnotation),
          expression_(expression),
          isConst_(isConst)
    {
    }
    [[nodiscard]] const Expression *Expr() const noexcept
    {
        return expression_;
    }

    [[nodiscard]] Expression *Expr() noexcept;
    void SetExpr(Expression *expr) noexcept;
    [[nodiscard]] bool HasWrittenType() const noexcept;

    [[nodiscard]] bool IsConst() const noexcept
    {
        return isConst_;
    }

    [[nodiscard]] TSAsExpression *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    Expression *expression_;
    bool isConst_;
};
}  // namespace ark::es2panda::ir

#endif
