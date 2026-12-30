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
class Expression : public TypedAstNode {
public:
    Expression() = delete;
    ~Expression() override = default;

    Expression &operator=(const Expression &) = delete;
    NO_MOVE_SEMANTIC(Expression);

    checker::Type *SetTsType(checker::Type *type) noexcept
    {
        if (type == nullptr) {
            SetConditionValue(std::nullopt);
        }
        return TypedAstNode::SetTsType(type);
    }

    [[nodiscard]] std::optional<bool> ConditionValue() const noexcept
    {
        auto condition = ConditionField::Decode(bitFields_);
        if (TsType() == nullptr || condition == Condition::UNKNOWN) {
            return std::nullopt;
        }
        return condition == Condition::TRUE_VALUE;
    }

    void SetConditionValue(std::optional<bool> value) noexcept
    {
        auto condition = Condition::UNKNOWN;
        if (value.has_value()) {
            condition = *value ? Condition::TRUE_VALUE : Condition::FALSE_VALUE;
        }
        ConditionField::Set(condition, &bitFields_);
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

    bool IsBrokenExpression() const noexcept;

    [[nodiscard]] virtual std::string ToString() const;

protected:
    explicit Expression(AstNodeType const type) : TypedAstNode(type) {}
    explicit Expression(AstNodeType const type, ModifierFlags const flags) : TypedAstNode(type, flags) {}

    Expression(Expression const &other) : TypedAstNode(static_cast<TypedAstNode const &>(other))
    {
        // A cloned expression has not been checked in its new context.
        SetConditionValue(std::nullopt);
    }

    enum class Condition : uint8_t { UNKNOWN, FALSE_VALUE, TRUE_VALUE };
    using ConditionField = TypeField::NextField<Condition, 2U>;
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
