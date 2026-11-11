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

#ifndef ES2PANDA_IR_NEW_CLASS_INSTANCE_EXPRESSION_H
#define ES2PANDA_IR_NEW_CLASS_INSTANCE_EXPRESSION_H

#include "compiler/core/vReg.h"
#include "ir/expression.h"

namespace ark::es2panda::checker {
class SemanticAnalyzer;
class Signature;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::compiler {
class AstCompiler;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::ir {

class ClassDefinition;

class NewClassInstanceExpression final : public Expression {
public:
    NewClassInstanceExpression() = delete;
    ~NewClassInstanceExpression() override = default;

    NO_COPY_SEMANTIC(NewClassInstanceExpression);
    NO_MOVE_SEMANTIC(NewClassInstanceExpression);

    explicit NewClassInstanceExpression(ir::Expression *const typeReference, ArenaVector<ir::Expression *> &&arguments)
        : Expression(AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION),
          typeReference_(typeReference),
          arguments_(std::move(arguments))
    {
    }
    // NOTE (csabahurton): these friend relationships can be removed once there are getters for private fields
    friend class checker::SemanticAnalyzer;
    friend class compiler::AstCompiler;

    explicit NewClassInstanceExpression(NewClassInstanceExpression const &other, ArenaAllocator *allocator);

    [[nodiscard]] ir::Expression *GetTypeRef() const noexcept
    {
        return typeReference_;
    }

    void SetTypeRef(ir::Expression *typeRef)
    {
        typeReference_ = typeRef;
        typeRef->SetParent(this);
    }

    [[nodiscard]] ArenaVector<ir::Expression *> &GetArguments() noexcept
    {
        return arguments_;
    }

    [[nodiscard]] const ArenaVector<ir::Expression *> &GetArguments() const noexcept
    {
        return arguments_;
    }

    void SetArguments(ArenaVector<ir::Expression *> &&argumentsList)
    {
        arguments_ = std::move(argumentsList);

        for (auto *argument : arguments_) {
            argument->SetParent(this);
        }
    }

    [[nodiscard]] checker::Signature *Signature() const noexcept
    {
        return signature_;
    }

    void SetSignature(checker::Signature *const signature) noexcept
    {
        signature_ = signature;
    }

    void AddToArgumentsFront(ir::Expression *expr)
    {
        arguments_.insert(arguments_.begin(), expr);
    }

    [[nodiscard]] NewClassInstanceExpression *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;

    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    static bool TypeIsAllowedForInstantiation(checker::Type *type);

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    void CleanUp() override
    {
        AstNode::CleanUp();
        signature_ = nullptr;
    }

private:
    ir::Expression *typeReference_;
    ArenaVector<ir::Expression *> arguments_;
    checker::Signature *signature_ {};
};
}  // namespace ark::es2panda::ir

#endif
