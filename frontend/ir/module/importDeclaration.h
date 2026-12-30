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

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::ir {
class Identifier;
class StringLiteral;

Identifier *ImportBinding(AstNode *specifier);

enum class ImportKinds { ALL, TYPES };
using ExportKinds = ImportKinds;

class ImportDeclaration final : public Statement {
public:
    ImportDeclaration(StringLiteral *source, parser::Program *target, ArenaVector<AstNode *> &&specifiers,
                      ImportKinds kind)
        : Statement(AstNodeType::IMPORT_DECLARATION),
          source_(source),
          target_(target),
          specifiers_(std::move(specifiers)),
          importKinds_(kind)
    {
    }

    const StringLiteral *Source() const
    {
        return source_;
    }

    // The parser resolves the request once. A declaration may later be
    // associated with an implementation in the same compilation.
    parser::Program *Target() const
    {
        return target_;
    }

    bool IsValid() const
    {
        return target_ != nullptr;
    }

    const ArenaVector<AstNode *> &Specifiers() const
    {
        return specifiers_;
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
        return importKinds_ == ImportKinds::TYPES;
    }

private:
    StringLiteral *source_;
    parser::Program *target_;
    ArenaVector<AstNode *> specifiers_;
    ImportKinds importKinds_;
};
}  // namespace ark::es2panda::ir

#endif
