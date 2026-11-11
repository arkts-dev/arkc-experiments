/*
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

#ifndef ES2PANDA_IR_PACKAGE_DECLARATION_H
#define ES2PANDA_IR_PACKAGE_DECLARATION_H

#include "ir/statement.h"

namespace ark::es2panda::ir {

class PackageDeclaration final : public Statement {
public:
    PackageDeclaration() = delete;
    ~PackageDeclaration() override = default;

    NO_COPY_SEMANTIC(PackageDeclaration);
    NO_MOVE_SEMANTIC(PackageDeclaration);

    explicit PackageDeclaration(ir::Expression *const name) : Statement(AstNodeType::PACKAGE_DECLARATION), name_(name)
    {
    }

    [[nodiscard]] PackageDeclaration *Clone(ArenaAllocator *allocator, AstNode *parent) override;

    void TransformChildren(const NodeTransformer &cb, std::string_view transformationName) override;
    void Iterate(const NodeTraverser &cb) const override;

    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    const ir::Expression *Name() const
    {
        return name_;
    }

private:
    ir::Expression *name_;
};
}  // namespace ark::es2panda::ir

#endif
