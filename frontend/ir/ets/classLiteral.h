/*
 * Copyright (c) 2021-2024 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_CLASS_LITERAL_H
#define ES2PANDA_IR_CLASS_LITERAL_H

#include "ir/expression.h"

namespace ark::es2panda::checker {
class SemanticAnalyzer;
}  // namespace ark::es2panda::checker

namespace ark::es2panda::compiler {
class AstCompiler;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::ir {

class ClassLiteral final : public Expression {
public:
    ClassLiteral() = delete;
    ~ClassLiteral() override = default;

    NO_COPY_SEMANTIC(ClassLiteral);
    NO_MOVE_SEMANTIC(ClassLiteral);

    explicit ClassLiteral(ir::TypeNode *const expr) : Expression(AstNodeType::CLASS_LITERAL), expr_(expr) {}

    [[nodiscard]] ClassLiteral *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    [[nodiscard]] ir::TypeNode *Expr() const noexcept
    {
        return expr_;
    }

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    ir::TypeNode *expr_;
};
}  // namespace ark::es2panda::ir

#endif
