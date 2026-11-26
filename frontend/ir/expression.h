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

#ifndef ES2PANDA_IR_EXPRESSION_H
#define ES2PANDA_IR_EXPRESSION_H

#include "ir/typed.h"

#include <optional>

namespace ark::es2panda::ir {
class Literal;
class TypeNode;
class AnnotatedExpression;

class Expression : public TypedAstNode {
public:
    Expression() = delete;
    ~Expression() override = default;

    Expression &operator=(const Expression &) = delete;
    NO_MOVE_SEMANTIC(Expression);

    checker::Type *SetTsType(checker::Type *type) noexcept
    {
        if (type == nullptr) {
            conditionValue_.reset();
        }
        return TypedAstNode::SetTsType(type);
    }

    [[nodiscard]] std::optional<bool> ConditionValue() const noexcept
    {
        return TsType() == nullptr ? std::nullopt : conditionValue_;
    }

    void SetConditionValue(std::optional<bool> value) noexcept
    {
        conditionValue_ = value;
    }

    [[nodiscard]] bool IsGrouped() const noexcept
    {
        return AstNode::AsMutable<Expression>()->HasAstNodeFlags(AstNodeFlags::IS_GROUPED);
    }

    void SetGrouped() noexcept
    {
        if (!IsGrouped()) {
            AstNode::AsMutable<Expression>()->SetAstNodeFlags(AstNodeFlags::IS_GROUPED);
        }
    }

    [[nodiscard]] const Literal *AsLiteral() const
    {
        ES2PANDA_ASSERT(IsLiteral());
        return reinterpret_cast<const Literal *>(AsMutable<Expression>());
    }

    [[nodiscard]] Literal *AsLiteral()
    {
        ES2PANDA_ASSERT(IsLiteral());
        return reinterpret_cast<Literal *>(AsMutable<Expression>());
    }

    [[nodiscard]] virtual bool IsLiteral() const noexcept
    {
        return false;
    }

    [[nodiscard]] virtual bool IsTypeNode() const noexcept
    {
        return false;
    }

    [[nodiscard]] virtual bool IsAnnotatedExpression() const noexcept
    {
        return false;
    }

    [[nodiscard]] bool IsExpression() const noexcept override
    {
        return true;
    }

    [[nodiscard]] TypeNode *AsTypeNode()
    {
        ES2PANDA_ASSERT(IsTypeNode());
        return reinterpret_cast<TypeNode *>(AsMutable<Expression>());
    }

    [[nodiscard]] const TypeNode *AsTypeNode() const
    {
        ES2PANDA_ASSERT(IsTypeNode());
        return reinterpret_cast<const TypeNode *>(AsMutable<Expression>());
    }

    [[nodiscard]] AnnotatedExpression *AsAnnotatedExpression()
    {
        ES2PANDA_ASSERT(IsAnnotatedExpression());
        return reinterpret_cast<AnnotatedExpression *>(AsMutable<Expression>());
    }

    [[nodiscard]] const AnnotatedExpression *AsAnnotatedExpression() const
    {
        ES2PANDA_ASSERT(IsAnnotatedExpression());
        return reinterpret_cast<const AnnotatedExpression *>(AsMutable<Expression>());
    }

    bool IsBrokenExpression() const noexcept;

    [[nodiscard]] virtual std::string ToString() const;

protected:
    explicit Expression(AstNodeType const type) : TypedAstNode(type) {}
    explicit Expression(AstNodeType const type, ModifierFlags const flags) : TypedAstNode(type, flags) {}

    Expression(Expression const &other) : TypedAstNode(static_cast<TypedAstNode const &>(other)) {}

private:
    // Completed predicate evidence belongs to this checked expression. Like
    // checked types, it is discarded by source cloning and semantic cleanup.
    std::optional<bool> conditionValue_;
};

class AnnotatedExpression : public Annotated<Expression> {
public:
    AnnotatedExpression() = delete;
    ~AnnotatedExpression() override = default;

    NO_COPY_SEMANTIC(AnnotatedExpression);
    NO_MOVE_SEMANTIC(AnnotatedExpression);

    [[nodiscard]] bool IsAnnotatedExpression() const noexcept override
    {
        return true;
    }

    void SetTypeAnnotation(TypeNode *typeAnnotation);

protected:
    explicit AnnotatedExpression(AstNodeType const type, TypeNode *const typeAnnotation)
        : Annotated<Expression>(type, typeAnnotation)
    {
    }
    explicit AnnotatedExpression(AstNodeType const type) : Annotated<Expression>(type) {}

    explicit AnnotatedExpression(AnnotatedExpression const &other, ArenaAllocator *allocator);
};

class MaybeOptionalExpression : public Expression {
public:
    MaybeOptionalExpression() = delete;
    ~MaybeOptionalExpression() override = default;

    MaybeOptionalExpression &operator=(const MaybeOptionalExpression &) = delete;
    NO_MOVE_SEMANTIC(MaybeOptionalExpression);

    [[nodiscard]] bool IsOptional() const noexcept
    {
        return AsMutable<MaybeOptionalExpression>()->optional_;
    }

    void ClearOptional() noexcept
    {
        AsMutable<MaybeOptionalExpression>()->optional_ = false;
    }

protected:
    explicit MaybeOptionalExpression(AstNodeType type, bool optional) : Expression(type), optional_(optional) {}
    explicit MaybeOptionalExpression(AstNodeType type, ModifierFlags flags, bool optional)
        : Expression(type, flags), optional_(optional)
    {
    }

    MaybeOptionalExpression(MaybeOptionalExpression const &other) : Expression(static_cast<Expression const &>(other))
    {
        optional_ = other.optional_;
    }

private:
    bool optional_;
};

}  // namespace ark::es2panda::ir

#endif /* ES2PANDA_IR_EXPRESSION_H */
