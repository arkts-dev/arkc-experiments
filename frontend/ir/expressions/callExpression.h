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

#ifndef ES2PANDA_IR_EXPRESSION_CALL_EXPRESSION_H
#define ES2PANDA_IR_EXPRESSION_CALL_EXPRESSION_H

#include "ir/base/scriptFunction.h"
#include "ir/expression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "varbinder/variable.h"

namespace ark::es2panda::checker {
class NodeChecker;
class Signature;
class ArrowType;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::compiler {
class AstCompiler;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::ir {
class TSTypeParameterInstantiation;

class CallExpression final : public MaybeOptionalExpression {
public:
    CallExpression() = delete;
    ~CallExpression() override = default;

    NO_COPY_SEMANTIC(CallExpression);
    NO_MOVE_SEMANTIC(CallExpression);

    explicit CallExpression(Expression *const callee, ArenaVector<Expression *> &&arguments,
                            TSTypeParameterInstantiation *const typeParams, bool const optional,
                            bool const trailingComma = false)
        : MaybeOptionalExpression(AstNodeType::CALL_EXPRESSION, optional),
          callee_(callee),
          typeParams_(typeParams),
          arguments_(std::move(arguments)),
          trailingLambdaInfo_({nullptr, false, false, trailingComma})
    {
    }

    explicit CallExpression(CallExpression const &other, ArenaAllocator *allocator);

    // NOTE (csabahurton): these friend relationships can be removed once there are getters for private fields
    friend class checker::NodeChecker;
    friend class compiler::AstCompiler;

    const Expression *Callee() const
    {
        return callee_;
    }

    [[nodiscard]] Expression *Callee() noexcept
    {
        return callee_;
    }

    void SetCallee(Expression *callee) noexcept
    {
        callee_ = callee;
        callee_->SetParent(this);
    }

    [[nodiscard]] const TSTypeParameterInstantiation *TypeParams() const noexcept
    {
        return typeParams_;
    }

    [[nodiscard]] TSTypeParameterInstantiation *TypeParams() noexcept
    {
        return typeParams_;
    }

    [[nodiscard]] const ArenaVector<Expression *> &Arguments() const noexcept
    {
        return arguments_;
    }

    [[nodiscard]] ArenaVector<Expression *> &Arguments() noexcept
    {
        return arguments_;
    }

    void SetArguments(ArenaVector<Expression *> &&argumentsList);

    [[nodiscard]] bool HasTrailingComma() const noexcept
    {
        return trailingLambdaInfo_.hasTrailingComma;
    }

    [[nodiscard]] checker::Signature const *Signature() noexcept
    {
        return signature_;
    }

    [[nodiscard]] checker::Signature const *Signature() const noexcept
    {
        return signature_;
    }

    void SetSignature(checker::Signature const *const signature) noexcept
    {
        signature_ = signature;
    }

    // The existing immutable source arrow whose protocol this call checked.
    // Method declaration groups never use this value-invocation metadata.
    checker::ArrowType const *ArrowView() const noexcept
    {
        return arrowView_;
    }

    void SetArrowView(checker::ArrowType const *type) noexcept
    {
        arrowView_ = type;
    }

    void SetTypeParams(TSTypeParameterInstantiation *typeParams) noexcept;

    [[nodiscard]] checker::Type *UncheckedType() const noexcept
    {
        return uncheckedType_;
    }

    void SetUncheckedType(checker::Type *type) noexcept
    {
        uncheckedType_ = type;
    }

    void SetTrailingBlock(ir::BlockStatement *const block) noexcept;

    bool IsExtensionAccessorCall();

    [[nodiscard]] ir::BlockStatement *TrailingBlock() const noexcept
    {
        return trailingLambdaInfo_.block;
    }

    void SetIsTrailingBlockInNewLine(bool const isNewLine) noexcept
    {
        trailingLambdaInfo_.isBlockInNewLine = isNewLine;
    }

    [[nodiscard]] bool IsTrailingBlockInNewLine() const noexcept
    {
        return trailingLambdaInfo_.isBlockInNewLine;
    }

    void SetIsTrailingCall(bool const isTrailingCall) noexcept
    {
        trailingLambdaInfo_.isTrailingCall = isTrailingCall;
    }

    [[nodiscard]] bool IsTrailingCall() const noexcept
    {
        return trailingLambdaInfo_.isTrailingCall;
    }

    bool IsConstructorCall() const noexcept
    {
        return callee_->IsThisExpression() || callee_->IsSuperExpression();
    }

    [[nodiscard]] CallExpression *Clone(ArenaAllocator *allocator, AstNode *parent) override;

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
        signature_ = nullptr;
        arrowView_ = nullptr;
        uncheckedType_ = nullptr;
    }

private:
    struct TrailingLambdaInfo final {
        EPtr<ir::BlockStatement> block {nullptr};
        bool isTrailingCall {false};
        bool isBlockInNewLine {false};
        bool hasTrailingComma {false};
    };

protected:
    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    EPtr<Expression> callee_;
    EPtr<TSTypeParameterInstantiation> typeParams_;
    ArenaVector<Expression *> arguments_;
    EPtr<const checker::Signature> signature_ {};
    EPtr<const checker::ArrowType> arrowView_ {};
    // for trailing lambda feature in ets
    TrailingLambdaInfo trailingLambdaInfo_ {};
    EPtr<checker::Type> uncheckedType_ {};
    // NOLINTEND(misc-non-private-member-variables-in-classes)
};
}  // namespace ark::es2panda::ir

#endif
