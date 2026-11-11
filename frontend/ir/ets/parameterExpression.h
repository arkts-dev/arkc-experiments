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

#ifndef ES2PANDA_IR_EXPRESSION_PARAMETER_EXPRESSION_H
#define ES2PANDA_IR_EXPRESSION_PARAMETER_EXPRESSION_H

#include "ir/annotationAllowed.h"
#include "ir/expression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/annotationUsage.h"

namespace ark::es2panda::checker {
class SemanticAnalyzer;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::ir {

class ParameterExpression final : public AnnotationAllowed<Expression> {
public:
    ParameterExpression() = delete;
    ~ParameterExpression() override = default;

    NO_COPY_SEMANTIC(ParameterExpression);
    NO_MOVE_SEMANTIC(ParameterExpression);

    explicit ParameterExpression(AnnotatedExpression *identOrSpread, bool isOptional, ArenaAllocator *const allocator);

    explicit ParameterExpression(AnnotatedExpression *identOrSpread, ir::Expression *initializer,
                                 ArenaAllocator *const allocator);

    [[nodiscard]] const util::StringView &Name() const noexcept;

    [[nodiscard]] const Identifier *Ident() const noexcept;
    [[nodiscard]] Identifier *Ident() noexcept;

    void SetIdent(Identifier *ident) noexcept
    {
        this->GetOrCreateHistoryNodeAs<ParameterExpression>()->ident_ = ident;
        ES2PANDA_ASSERT(ident);
        ident->SetParent(this);
    }

    SpreadElement *Spread() noexcept
    {
        return GetHistoryNodeAs<ParameterExpression>()->spread_;
    }

    const SpreadElement *Spread() const noexcept
    {
        return GetHistoryNodeAs<ParameterExpression>()->spread_;
    }

    void SetSpread(SpreadElement *spread);

    [[nodiscard]] const SpreadElement *RestParameter() const noexcept;
    [[nodiscard]] SpreadElement *RestParameter() noexcept;

    [[nodiscard]] const Expression *Initializer() const noexcept;
    [[nodiscard]] Expression *Initializer() noexcept;

    void SetLexerSaved(util::StringView savedLexer);
    [[nodiscard]] util::StringView LexerSaved() const noexcept;

    [[nodiscard]] varbinder::Variable *Variable() const noexcept;
    void SetVariable(varbinder::Variable *variable) noexcept;

    [[nodiscard]] TypeNode const *TypeAnnotation() const noexcept;
    [[nodiscard]] TypeNode *TypeAnnotation() noexcept;

    void SetTypeAnnotation(TypeNode *typeNode) noexcept;

    [[nodiscard]] bool IsOptional() const noexcept
    {
        return GetHistoryNodeAs<ParameterExpression>()->isOptional_;
    }

    void SetOptional(bool value) noexcept
    {
        this->GetOrCreateHistoryNodeAs<ParameterExpression>()->isOptional_ = value;
        ES2PANDA_ASSERT(IsOptional() || Initializer() == nullptr);
    }

    void SetInitializer(Expression *initExpr) noexcept
    {
        this->GetOrCreateHistoryNodeAs<ParameterExpression>()->initializer_ = initExpr;
        ES2PANDA_ASSERT(IsOptional() || Initializer() == nullptr);
    }

    [[nodiscard]] bool IsRestParameter() const noexcept
    {
        return Spread() != nullptr;
    }

    [[nodiscard]] std::size_t GetRequiredParams() const noexcept
    {
        return GetHistoryNodeAs<ParameterExpression>()->extraValue_;
    }

    void SetRequiredParams(std::size_t const extraValue);

    [[nodiscard]] ParameterExpression *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void Iterate(const NodeTraverser &cb) const override;
    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    friend class SizeOfNodeTest;

    EPtr<Identifier> ident_;
    EPtr<Expression> initializer_ = nullptr;
    EPtr<SpreadElement> spread_ = nullptr;
    util::StringView savedLexer_ = "";
    std::size_t extraValue_ = 0U;
    bool isOptional_ = false;
};
}  // namespace ark::es2panda::ir

#endif
