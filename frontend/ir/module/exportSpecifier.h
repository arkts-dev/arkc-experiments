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

#ifndef ES2PANDA_IR_MODULE_EXPORT_SPECIFIER_H
#define ES2PANDA_IR_MODULE_EXPORT_SPECIFIER_H

#include "ir/statement.h"
#include "ir/astNodeHelpers.h"

namespace ark::es2panda::ir {
class Identifier;

class ExportSpecifier final : public Statement {
public:
    explicit ExportSpecifier(Identifier *local, Identifier *alias = nullptr)
        : Statement(AstNodeType::EXPORT_SPECIFIER), local_(local), alias_(alias)
    {
    }

    explicit ExportSpecifier(Expression *value) : Statement(AstNodeType::EXPORT_SPECIFIER), value_(value)
    {
        AddModifiers(ModifierFlags::DEFAULT_EXPORT);
    }

    Identifier *Local()
    {
        return local_;
    }

    const Identifier *Local() const
    {
        return local_;
    }

    const Identifier *Exported() const
    {
        return alias_ != nullptr ? alias_ : local_;
    }

    const Expression *DefaultValue() const
    {
        return value_;
    }

    Expression *BindDefaultValue(Identifier *local);

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    [[nodiscard]] bool IsDefaultExport() const noexcept
    {
        return ir::IsDefaultExported(this);
    }

private:
    Identifier *local_ {};
    Identifier *alias_ {};
    Expression *value_ {};
};
}  // namespace ark::es2panda::ir

#endif
