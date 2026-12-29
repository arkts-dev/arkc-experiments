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

#include "checker/types/type.h"
#include "ir/expression.h"
#include "libarkbase/utils/span.h"
#include "varbinder/variable.h"

#include <utility>
#include <variant>

namespace ark::es2panda::checker {
class ObjectType;
struct SignatureMatch;
struct UnionDispatchArm;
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
        std::variant<checker::SignatureMatch const *, varbinder::LocalVariable *, checker::AccessorResolution const *>;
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
        ReplaceChild(object_, object);
    }

    void SetProperty(Expression *prop) noexcept
    {
        ReplaceChild(property_, prop);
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

    [[nodiscard]] bool HasMemberKind(MemberExpressionKind kind) const noexcept
    {
        return (kind_ & kind) != 0;
    }

    checker::AccessorResolution const *Accessors() const noexcept
    {
        return accessors_;
    }

    void SetAccessors(checker::AccessorResolution const *accessors) noexcept
    {
        accessors_ = accessors;
    }

    void ClearResolution() noexcept
    {
        accessors_ = nullptr;
        receiverType_ = nullptr;
        uncheckedType_ = nullptr;
        unionAccess_ = nullptr;
    }

    // The checked receiver facet is independent of all source facts retained by
    // Object(). A conjunction can select an object, array or tuple operation.
    [[nodiscard]] checker::Type *ReceiverType() const noexcept
    {
        return receiverType_;
    }

    void SubstituteAccessTypes(checker::TypeRelation *relation, checker::Substitution const &substitution);

    void SetReceiverType(checker::Type *type) noexcept
    {
        receiverType_ = type;
    }

    [[nodiscard]] checker::ObjectType *ObjType() const noexcept;

    void SetPropVar(varbinder::LocalVariable *propVar) noexcept
    {
        ES2PANDA_ASSERT(Property());
        Property()->SetVariable(propVar);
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

    void AddComponentTypeMemberAccessor(ArenaAllocator *allocator, checker::Type *type, MemberAccessor accessor);
    // Union access records each alternative. Single accessors use Accessors().
    ComponentAccessorView GetComponentTypeMemberAccessors() const;

    using Dispatch = Span<checker::UnionDispatchArm const>;
    void SetUnionDispatch(Dispatch reads, Dispatch writes)
    {
        unionAccess_->reads = reads;
        unionAccess_->writes = writes;
    }

    Dispatch ReadDispatch() const
    {
        return unionAccess_->reads;
    }

    Dispatch WriteDispatch() const
    {
        return unionAccess_->writes;
    }

    std::string ToString() const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

protected:
    MemberExpression(MemberExpression const &other)
        : MaybeOptionalExpression(other),
          kind_(other.kind_),
          computed_(other.computed_),
          accessors_(other.accessors_),
          uncheckedType_(other.uncheckedType_),
          receiverType_(other.receiverType_)
    {
    }

private:
    EPtr<Expression> object_ = nullptr;
    EPtr<Expression> property_ = nullptr;
    MemberExpressionKind const kind_;
    bool const computed_;
    EPtr<checker::AccessorResolution const> accessors_ {nullptr};
    EPtr<checker::Type> uncheckedType_ {};
    EPtr<checker::Type> receiverType_ {};
    struct UnionAccess {
        explicit UnionAccess(ArenaAllocator *allocator) : bindings(allocator->Adapter()) {}

        ComponentTypeMemberAccessors bindings;
        Dispatch reads;
        Dispatch writes;
    };
    EPtr<UnionAccess> unionAccess_ {};
};
}  // namespace ark::es2panda::ir

#endif
