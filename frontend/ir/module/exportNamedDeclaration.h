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

#ifndef ES2PANDA_IR_MODULE_EXPORT_DECLARATION_H
#define ES2PANDA_IR_MODULE_EXPORT_DECLARATION_H

#include "ir/statement.h"

namespace ark::es2panda::ir {
class ExportSpecifier;

class ExportNamedDeclaration final : public Statement {
public:
    explicit ExportNamedDeclaration(ArenaVector<ExportSpecifier *> &&specifiers)
        : Statement(AstNodeType::EXPORT_NAMED_DECLARATION), specifiers_(std::move(specifiers))
    {
    }

    [[nodiscard]] const ArenaVector<ExportSpecifier *> &Specifiers() const noexcept
    {
        return specifiers_;
    }

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    ArenaVector<ExportSpecifier *> specifiers_;
};
}  // namespace ark::es2panda::ir

#endif
