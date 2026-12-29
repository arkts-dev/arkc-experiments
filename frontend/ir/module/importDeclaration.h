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

#ifndef ES2PANDA_IR_MODULE_IMPORT_DECLARATION_H
#define ES2PANDA_IR_MODULE_IMPORT_DECLARATION_H

#include "ir/statement.h"
#include "libarkbase/utils/span.h"

namespace ark::es2panda::ir {
class Identifier;
class StringLiteral;

Identifier *ImportBinding(AstNode *specifier);

enum class ImportKinds { ALL, TYPES };
using ExportKinds = ImportKinds;

class ImportDeclaration : public Statement {
public:
    void EmplaceSpecifiers(AstNode *source);
    void ClearSpecifiers();
    void SetValueSpecifiers(AstNode *source, size_t index);
    [[nodiscard]] ArenaVector<AstNode *> &SpecifiersForUpdate();

    explicit ImportDeclaration(StringLiteral *source, ArenaVector<AstNode *> &&specifiers,
                               const ImportKinds importKinds = ImportKinds::ALL)
        : Statement(AstNodeType::IMPORT_DECLARATION),
          source_(source),
          specifiers_(std::move(specifiers)),
          importKinds_(importKinds)
    {
    }

    const StringLiteral *Source() const
    {
        return AsMutable<ImportDeclaration>()->source_;
    }

    StringLiteral *Source()
    {
        return AsMutable<ImportDeclaration>()->source_;
    }

    void SetSource(StringLiteral *source);

    const ArenaVector<AstNode *> &Specifiers() const
    {
        return AsMutable<ImportDeclaration>()->specifiers_;
    }

    void SetSpecifiers(ArenaVector<AstNode *> &&specifiersList)
    {
        auto newNode = AsMutable<ImportDeclaration>();
        auto &specifiers = newNode->specifiers_;
        specifiers = std::move(specifiersList);

        for (auto *specifier : specifiers) {
            specifier->SetParent(newNode);
        }
    }

    void TransformChildren(const NodeTransformer &cb) override;
    void Iterate(const NodeTraverser &cb) const override;
    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;
    void DumpImport(SrcDumper *dumper, Span<AstNode *const> specifiers) const;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

    bool IsTypeKind() const
    {
        return AsMutable<ImportDeclaration>()->importKinds_ == ImportKinds::TYPES;
    }

private:

    StringLiteral *source_;
    ArenaVector<AstNode *> specifiers_;
    ImportKinds importKinds_;
};
}  // namespace ark::es2panda::ir

#endif
