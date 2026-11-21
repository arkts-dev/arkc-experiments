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

#ifndef ES2PANDA_IR_EXPRESSION_MEMBER_EXPRESSION_H
#define ES2PANDA_IR_EXPRESSION_MEMBER_EXPRESSION_H

#include "ir/expression.h"
#include "libarkbase/utils/span.h"
#include "varbinder/variable.h"

#include <optional>
#include <utility>
#include <variant>

namespace ark::es2panda::compiler {
class AstCompiler;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::checker {
class ObjectType;
class Signature;
class MethodType;
class NodeChecker;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
class AccessorResolution;
}

namespace ark::es2panda::ir {

using ENUMBITOPS_OPERATORS;

enum class MemberExpressionKind : uint8_t {
    NONE = 0,
    ELEMENT_ACCESS = 1U << 0U,
    PROPERTY_ACCESS = 1U << 1U,
    GETTER = 1U << 2U,
    SETTER = 1U << 3U,
};

}  // namespace ark::es2panda::ir

template <>
struct enumbitops::IsAllowedType<ark::es2panda::ir::MemberExpressionKind> final : std::true_type {};

namespace ark::es2panda::ir {

class MemberExpression final : public MaybeOptionalExpression {
    friend class checker::NodeChecker;

private:
    struct Tag final {};

public:
    MemberExpression() = delete;
    ~MemberExpression() override = default;

    MemberExpression &operator=(const MemberExpression &) = delete;
    NO_MOVE_SEMANTIC(MemberExpression);

    // A property operation is the exact checked read/write pair, not a method
    // group from which a later phase is allowed to choose another accessor.
    using MemberAccessor =
        std::variant<checker::Signature const *, varbinder::LocalVariable *, checker::AccessorResolution const *>;
    using ComponentTypeMemberAccessors = ArenaVector<std::pair<checker::Type *, MemberAccessor>>;
    using ComponentAccessorView = Span<ComponentTypeMemberAccessors::value_type const>;

    explicit MemberExpression(Expression *object, Expression *property, MemberExpressionKind kind, bool computed,
                              bool optional)
        : MaybeOptionalExpression(AstNodeType::MEMBER_EXPRESSION, optional),
          object_(object),
          property_(property),
          kind_(kind),
          computed_(computed)
    {
    }

    explicit MemberExpression(Tag tag, MemberExpression const &other, ArenaAllocator *allocator);

    // NOTE (csabahurton): these friend relationships can be removed once there are getters for private fields
    friend class compiler::AstCompiler;

    [[nodiscard]] Expression *Object() noexcept
    {
        return object_;
    }

    [[nodiscard]] const Expression *Object() const noexcept
    {
        return object_;
    }

    void SetObject(Expression *object) noexcept
    {
        object_ = object;
        object_->SetParent(this);
    }

    void SetProperty(Expression *prop) noexcept
    {
        property_ = prop;
        property_->SetParent(this);
    }

    [[nodiscard]] Expression *Property() noexcept
    {
        return property_;
    }

    [[nodiscard]] const Expression *Property() const noexcept
    {
        return property_;
    }

    [[nodiscard]] varbinder::LocalVariable *PropVar() noexcept
    {
        if (Kind() == MemberExpressionKind::ELEMENT_ACCESS) {
            return nullptr;
        }
        return Property()->Variable() != nullptr ? Property()->Variable()->AsLocalVariable() : nullptr;
    }

    [[nodiscard]] const varbinder::LocalVariable *PropVar() const noexcept
    {
        if (Kind() == MemberExpressionKind::ELEMENT_ACCESS) {
            return nullptr;
        }
        return Property()->Variable() != nullptr ? Property()->Variable()->AsLocalVariable() : nullptr;
    }

    [[nodiscard]] bool IsComputed() const noexcept
    {
        return computed_;
    }

    [[nodiscard]] MemberExpressionKind Kind() const noexcept
    {
        return kind_;
    }

    void AddMemberKind(MemberExpressionKind kind) noexcept
    {
        kind_ |= kind;
    }

    [[nodiscard]] bool HasMemberKind(MemberExpressionKind kind) const noexcept
    {
        return (kind_ & kind) != 0;
    }

    void RemoveMemberKind(MemberExpressionKind const kind) noexcept
    {
        kind_ &= ~kind;
    }

    checker::AccessorResolution const *Accessors() const noexcept
    {
        return accessors_;
    }

    void SetAccessors(checker::AccessorResolution const *accessors) noexcept
    {
        accessors_ = accessors;
    }

    [[nodiscard]] checker::ObjectType *ObjType() const noexcept
    {
        return objType_;
    }

    void SetPropVar(varbinder::LocalVariable *propVar) noexcept
    {
        ES2PANDA_ASSERT(Property());
        Property()->SetVariable(propVar);
    }

    void SetObjectType(checker::ObjectType *objType) noexcept
    {
        objType_ = objType;
    }

    [[nodiscard]] bool IsIgnoreBox() const noexcept
    {
        return ignoreBox_;
    }

    void SetIgnoreBox() noexcept
    {
        ignoreBox_ = true;
    }

    [[nodiscard]] checker::Type *UncheckedType() const noexcept
    {
        return uncheckedType_;
    }

    [[nodiscard]] bool IsPrivateReference() const noexcept;

    [[nodiscard]] MemberExpression *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void AddComponentTypeMemberAccessor(checker::Type *t, MemberAccessor m);
    // Ordinary bound members have no component dispatch table.
    ComponentAccessorView GetComponentTypeMemberAccessors() const;

    std::string ToString() const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    void CleanUp() override
    {
        AstNode::CleanUp();
        uncheckedType_ = nullptr;
        objType_ = nullptr;
        accessors_ = nullptr;
    }

protected:
    MemberExpression(MemberExpression const &other) : MaybeOptionalExpression(other)
    {
        kind_ = other.kind_;
        computed_ = other.computed_;
        ignoreBox_ = other.ignoreBox_;
        uncheckedType_ = other.uncheckedType_;
        objType_ = other.objType_;
        accessors_ = other.accessors_;
    }

private:
    EPtr<Expression> object_ = nullptr;
    EPtr<Expression> property_ = nullptr;
    MemberExpressionKind kind_;
    EPtr<checker::AccessorResolution const> accessors_ {nullptr};
    bool computed_;
    bool ignoreBox_ {false};
    EPtr<checker::Type> uncheckedType_ {};
    EPtr<checker::ObjectType> objType_ {};
    std::optional<ComponentTypeMemberAccessors> componentTypeMemberAccessors_ {};
};
}  // namespace ark::es2panda::ir

#endif
