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

#ifndef ES2PANDA_IR_EXPRESSION_LITERAL_NUMBER_LITERAL_H
#define ES2PANDA_IR_EXPRESSION_LITERAL_NUMBER_LITERAL_H

#include "ir/expressions/literal.h"
#include "lexer/token/number.h"
#include "util/ustring.h"

namespace ark::es2panda::ir {
class NumberLiteral final : public Literal {
public:
    NumberLiteral() = delete;
    ~NumberLiteral() override = default;

    NO_COPY_SEMANTIC(NumberLiteral);
    NO_MOVE_SEMANTIC(NumberLiteral);

    explicit NumberLiteral(lexer::Number const number) : Literal(AstNodeType::NUMBER_LITERAL), number_(number) {}

    [[nodiscard]] const util::StringView &Str() const noexcept
    {
        return number_.Str();
    }

    [[nodiscard]] lexer::Number &Number()
    {
        return number_;
    }

    [[nodiscard]] const lexer::Number &Number() const noexcept
    {
        return number_;
    }

    [[nodiscard]] bool IsNarrowingBlocked() const noexcept
    {
        return narrowingBlocked_;
    }

    void SetNarrowingBlocked(bool narrowingBlocked = true) noexcept
    {
        narrowingBlocked_ = narrowingBlocked;
    }

    [[nodiscard]] NumberLiteral *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    std::string ToString() const override;
    static std::string Format(const lexer::Number &number);

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    lexer::Number number_;
    bool narrowingBlocked_ = false;
};
}  // namespace ark::es2panda::ir

#endif /* NUMBER_LITERAL_H */
