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

#ifndef ES2PANDA_PARSER_INCLUDE_AST_PROPERTY_H
#define ES2PANDA_PARSER_INCLUDE_AST_PROPERTY_H

#include "ir/expression.h"
#include "ir/validationInfo.h"

#include <cstddef>
#include <variant>

namespace ark::es2panda::checker {
class Signature;
}

namespace ark::es2panda::varbinder {
class LocalVariable;
}

namespace ark::es2panda::ir {
enum class PropertyKind { INIT, GET, SET, PROTO };

class Property final : public Expression {
private:
    struct Tag final {};

public:
    struct EntryInitializer {
        checker::Signature const *method;
    };

    // A literal initializes a field, calls a selected method, or supplies
    // a readonly parameter of a generated implementation constructor.
    using Initializer =
        std::variant<std::monostate, varbinder::LocalVariable *, checker::Signature const *, size_t, EntryInitializer>;

    Initializer const &InitTarget() const noexcept
    {
        return target_;
    }

    void SetInitTarget(Initializer target) noexcept
    {
        target_ = target;
    }

    void CleanUp() override
    {
        AstNode::CleanUp();
        target_ = {};
    }

    Property() = delete;
    ~Property() override = default;

    Property &operator=(const Property &) = delete;
    NO_MOVE_SEMANTIC(Property);

    explicit Property(Expression *const key, Expression *const value)
        : Expression(AstNodeType::PROPERTY), kind_(PropertyKind::INIT), key_(key), value_(value)
    {
    }

    explicit Property(PropertyKind const kind, Expression *const key, Expression *const value, bool const isMethod,
                      bool const isComputed)
        : Expression(AstNodeType::PROPERTY),
          kind_(kind),
          key_(key),
          value_(value),
          isMethod_(isMethod),
          isShorthand_(false),
          isComputed_(isComputed)
    {
    }

    explicit Property(Tag tag, Property const &other, Expression *key, Expression *value);

    [[nodiscard]] Expression *Key() noexcept
    {
        return key_;
    }

    [[nodiscard]] const Expression *Key() const noexcept
    {
        return key_;
    }

    void SetKey(Expression *key)
    {
        key_ = key;

        if (key != nullptr) {
            key->SetParent(this);
        }
    }

    [[nodiscard]] const Expression *Value() const noexcept
    {
        return value_;
    }

    [[nodiscard]] Expression *Value() noexcept
    {
        return value_;
    }

    void SetValue(Expression *value) noexcept
    {
        if (Value() == value) {
            return;
        }

        if (value != nullptr) {
            value->SetParent(this);
        }
        this->value_ = value;
    }

    [[nodiscard]] PropertyKind Kind() const noexcept
    {
        return kind_;
    }

    void SetKind(PropertyKind kind) noexcept
    {
        kind_ = kind;
    }

    [[nodiscard]] bool IsMethod() const noexcept
    {
        return isMethod_;
    }

    [[nodiscard]] bool IsShorthand() const noexcept
    {
        return isShorthand_;
    }

    [[nodiscard]] bool IsComputed() const noexcept
    {
        return isComputed_;
    }

    [[nodiscard]] bool IsAccessor() const noexcept
    {
        return IsAccessorKind(kind_);
    }

    [[nodiscard]] static bool IsAccessorKind(PropertyKind kind) noexcept
    {
        return kind == PropertyKind::GET || kind == PropertyKind::SET;
    }

    [[nodiscard]] Property *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    bool ConvertibleToPatternProperty();

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

protected:
    Property(Property const &other) : Expression(static_cast<Expression const &>(other))
    {
        target_ = other.target_;
        kind_ = other.kind_;
        isMethod_ = other.isMethod_;
        isShorthand_ = other.isShorthand_;
        isComputed_ = other.isComputed_;
    }

private:
    Initializer target_ {};
    PropertyKind kind_;
    Expression *key_ = nullptr;
    Expression *value_ = nullptr;
    bool isMethod_ = false;
    bool isShorthand_ = true;
    bool isComputed_ = false;
};
}  // namespace ark::es2panda::ir

#endif
