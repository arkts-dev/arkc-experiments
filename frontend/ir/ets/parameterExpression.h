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

namespace ark::es2panda::ir {

struct ParameterExtras : AnnotationList {
    EPtr<Expression> initializer {};
    EPtr<VariableDeclaration> defaultDeclaration {};
};

class ParameterExpression final : public AnnotationAllowed<Expression, ParameterExtras> {
public:
    ParameterExpression() = delete;
    ~ParameterExpression() override = default;

    NO_COPY_SEMANTIC(ParameterExpression);
    NO_MOVE_SEMANTIC(ParameterExpression);

    enum class Kind : uint8_t { REQUIRED, OPTIONAL, REST };

    explicit ParameterExpression(Identifier *ident, TypeNode *annotation, Kind kind, ArenaAllocator *allocator,
                                 Expression *initializer = nullptr);

    [[nodiscard]] const util::StringView &Name() const noexcept
    {
        return ident_->Name();
    }

    [[nodiscard]] Identifier *Ident() noexcept
    {
        return ident_;
    }

    [[nodiscard]] const Identifier *Ident() const noexcept
    {
        return ident_;
    }

    void SetIdent(Identifier *ident) noexcept
    {
        ES2PANDA_ASSERT(ident != nullptr);
        ReplaceChild(ident_, ident);
    }

    [[nodiscard]] varbinder::Variable *Variable() const noexcept
    {
        return ident_->Variable();
    }

    void SetVariable(varbinder::Variable *variable) noexcept
    {
        ident_->SetVariable(variable);
    }

    [[nodiscard]] const TypeNode *TypeAnnotation() const noexcept
    {
        return annotation_;
    }

    [[nodiscard]] TypeNode *TypeAnnotation() noexcept
    {
        return annotation_;
    }

    [[nodiscard]] bool IsOptional() const noexcept
    {
        return KindField::Decode(bitFields_) == Kind::OPTIONAL;
    }

    [[nodiscard]] bool IsRestParameter() const noexcept
    {
        return KindField::Decode(bitFields_) == Kind::REST;
    }

    [[nodiscard]] const Expression *Initializer() const noexcept
    {
        return GetStorage() != nullptr ? GetStorage()->initializer : nullptr;
    }

    [[nodiscard]] Expression *Initializer() noexcept
    {
        return GetStorage() != nullptr ? GetStorage()->initializer : nullptr;
    }

    void SetInitializer(Expression *initializer) noexcept
    {
        ES2PANDA_ASSERT(IsOptional() || initializer == nullptr);
        if (initializer != nullptr || GetStorage() != nullptr) {
            ReplaceChild(EnsureStorage().initializer, initializer);
        }
    }

    // After lowering, the body owns the default expression and the initialized
    // binding. Ident() names the incoming, possibly undefined argument.
    void BindDefault(VariableDeclaration *declaration);

    [[nodiscard]] VariableDeclaration *DefaultDeclaration() const noexcept
    {
        return GetStorage() != nullptr ? GetStorage()->defaultDeclaration : nullptr;
    }

    [[nodiscard]] const Identifier *DeclaredIdent() const noexcept;

    [[nodiscard]] ParameterExpression *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void Iterate(const NodeTraverser &cb) const override;
    void TransformChildren(const NodeTransformer &cb) override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    EPtr<Identifier> ident_;
    EPtr<TypeNode> annotation_;
    using KindField = ConditionField::NextField<Kind, 2U>;
};
}  // namespace ark::es2panda::ir

#endif
