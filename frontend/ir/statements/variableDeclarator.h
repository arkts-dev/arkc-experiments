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

#ifndef ES2PANDA_IR_STATEMENT_VARIABLE_DECLARATOR_H
#define ES2PANDA_IR_STATEMENT_VARIABLE_DECLARATOR_H

#include "ir/expression.h"
#include "ir/statement.h"

namespace ark::es2panda::ir {

class VariableDeclarator final : public TypedStatement {
public:
    explicit VariableDeclarator(Expression *ident, Expression *init = nullptr, TypeNode *annotation = nullptr)
        : TypedStatement(AstNodeType::VARIABLE_DECLARATOR), id_(ident), annotation_(annotation), init_(init)
    {
    }

    TypeNode *TypeAnnotation() noexcept
    {
        return annotation_;
    }

    const TypeNode *TypeAnnotation() const noexcept
    {
        return annotation_;
    }

    TypeNode *TakeTypeAnnotation() noexcept;

    Expression *Init()
    {
        return init_;
    }

    const Expression *Init() const
    {
        return init_;
    }

    void SetInit(Expression *init)
    {
        ReplaceChild(init_, init);
    }

    Expression *Id()
    {
        return id_;
    }

    const Expression *Id() const
    {
        return id_;
    }

    // A pattern has one local per written name. Holes have no storage.
    template <class Visitor>
    void ForEachBinding(const Visitor &visit) const
    {
        if (id_->IsIdentifier()) {
            visit(id_->AsIdentifier());
        } else if (id_->IsDestructuring()) {
            id_->Iterate([&](AstNode *element) {
                if (element->IsIdentifier()) {
                    visit(element->AsIdentifier());
                }
            });
        }
    }

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] VariableDeclarator *Clone(ArenaAllocator *allocator, AstNode *parent) override;

private:
    EPtr<Expression> id_;
    EPtr<TypeNode> annotation_;
    EPtr<Expression> init_ {};
};
}  // namespace ark::es2panda::ir

#endif
