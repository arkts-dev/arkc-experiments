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

#ifndef ES2PANDA_IR_EXPRESSION_OBJECT_EXPRESSION_H
#define ES2PANDA_IR_EXPRESSION_OBJECT_EXPRESSION_H

#include "ir/expression.h"
#include "ir/validationInfo.h"
#include "varbinder/variable.h"

namespace ark::es2panda::checker {
class Signature;
}

namespace ark::es2panda::ir {
class ObjectExpression final : public AnnotatedExpression {
private:
    struct Tag final {};

public:
    ObjectExpression() = delete;
    ~ObjectExpression() override = default;

    NO_COPY_SEMANTIC(ObjectExpression);
    NO_MOVE_SEMANTIC(ObjectExpression);

    explicit ObjectExpression(AstNodeType nodeType, [[maybe_unused]] ArenaAllocator *allocator,
                              ArenaVector<Expression *> &&properties, bool trailingComma)
        : AnnotatedExpression(nodeType), properties_(std::move(properties)), trailingComma_(trailingComma)
    {
    }
    explicit ObjectExpression(Tag tag, ObjectExpression const &other, ArenaAllocator *allocator);

    [[nodiscard]] checker::Signature const *ConstructorSignature() const noexcept
    {
        return constructor_;
    }

    void SetConstructorSignature(checker::Signature const *signature) noexcept
    {
        constructor_ = signature;
    }

    struct MapInitialization {
        checker::Signature const *setter;
        ArenaVector<checker::Signature const *> traversals;
    };

    MapInitialization const *MapEntries() const noexcept
    {
        return mapEntries_;
    }

    void SetMapEntries(MapInitialization const *entries) noexcept
    {
        mapEntries_ = entries;
    }

    [[nodiscard]] const ArenaVector<Expression *> &Properties() const noexcept
    {
        return properties_;
    }

    [[nodiscard]] ArenaVector<Expression *> &Properties() noexcept
    {
        return properties_;
    }

    void SetProperties(ArenaVector<Expression *> &&propertiesList)
    {
        properties_ = std::move(propertiesList);

        for (auto &property : properties_) {
            property->SetParent(this);
        }
    }

    [[nodiscard]] bool IsDeclaration() const noexcept
    {
        return isDeclaration_;
    }

    [[nodiscard]] bool IsOptional() const noexcept
    {
        return optional_;
    }

    [[nodiscard]] bool HasMethodDefinition() const noexcept;

    [[nodiscard]] ObjectExpression *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    [[nodiscard]] bool ConvertibleToObjectPattern();
    void SetDeclaration();
    void SetOptional(bool optional);
    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    void CleanUp() override
    {
        AstNode::CleanUp();
        SetPreferredType(nullptr);
        ClearInitialization();
    }

    void CleanCheckInformation() override;

    void ClearInitialization() noexcept
    {
        constructor_ = nullptr;
        mapEntries_ = nullptr;
    }

private:
    ArenaVector<Expression *> properties_;
    checker::Signature const *constructor_ {};
    MapInitialization const *mapEntries_ {};
    bool isDeclaration_ {};
    bool trailingComma_ {};
    bool optional_ {};
};
}  // namespace ark::es2panda::ir

#endif
