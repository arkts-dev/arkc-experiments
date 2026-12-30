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
#include "util/ustring.h"

namespace ark::es2panda::parser {
class Program;
}  // namespace ark::es2panda::parser

namespace ark::es2panda::ir {
class Identifier;

// A dotted module request selects a provider independently of lexical bindings.
class ModuleName final : public AstNode {
public:
    explicit ModuleName(util::StringView name) : AstNode(AstNodeType::MODULE_NAME), name_(name) {}

    util::StringView Name() const
    {
        return name_;
    }

    void TransformChildren(const NodeTransformer &) override {}
    void Iterate(const NodeTraverser &) const override {}
    void Dump(AstDumper *dumper) const override;
    void Dump(SrcDumper *dumper) const override;

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    util::StringView name_;
};

Identifier *ImportBinding(AstNode *specifier);

enum class ImportKinds { ALL, TYPES, MODULE };

class ImportDeclaration final : public Statement {
public:
    ImportDeclaration(AstNode *source, parser::Program *target, ArenaVector<AstNode *> &&specifiers, ImportKinds kind)
        : Statement(AstNodeType::IMPORT_DECLARATION),
          source_(source),
          target_(target),
          specifiers_(std::move(specifiers)),
          importKinds_(kind)
    {
        ES2PANDA_ASSERT(source->IsModuleName() || source->IsStringLiteral());
    }

    const AstNode *Source() const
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

    bool IsModuleImport() const
    {
        return importKinds_ == ImportKinds::MODULE;
    }

    util::StringView SimpleModuleName() const;

    bool IsTypeOnly(const AstNode *specifier) const
    {
        return importKinds_ == ImportKinds::TYPES || specifier->HasAnyModifier(ModifierFlags::TYPE_ONLY);
    }

private:
    AstNode *source_;
    parser::Program *target_;
    ArenaVector<AstNode *> specifiers_;
    ImportKinds importKinds_;
};
}  // namespace ark::es2panda::ir

#endif
