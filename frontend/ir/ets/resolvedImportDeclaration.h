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

#ifndef ES2PANDA_IR_IMPORT_DECLARATION_H
#define ES2PANDA_IR_IMPORT_DECLARATION_H

#include "ir/module/importDeclaration.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "util/importPathManager.h"
#include "util/ustring.h"

namespace ark::es2panda::ir {
class StringLiteral;

class ResolvedImportDeclaration final : public ImportDeclaration {
public:
    ResolvedImportDeclaration(ir::StringLiteral *importPath, const util::ImportInfo &importInfo,
                              ArenaVector<AstNode *> &&specifiers, const ImportKinds importKinds = ImportKinds::ALL)
        : ImportDeclaration(importPath, std::move(specifiers), importKinds), importInfo_(importInfo)
    {
        SetType(AstNodeType::RESOLVED_IMPORT_DECLARATION);
    }

    ResolvedImportDeclaration(ir::StringLiteral *importPath, ArenaVector<AstNode *> &&specifiers,
                              const ImportKinds importKinds = ImportKinds::ALL)
        : ResolvedImportDeclaration(importPath, util::ImportInfo {}, std::move(specifiers), importKinds)
    {
    }

    void CopyImportInfoFrom(ResolvedImportDeclaration *other)
    {
        importInfo_ = other->importInfo_;
    }

    std::string_view DeclPath() const
    {
        return ImportInfo().DeclPath();
    }

    std::string_view OhmUrl() const
    {
        return ImportInfo().OhmUrl();
    }

    bool IsValid() const
    {
        return (Source()->Str() != ERROR_LITERAL) && ImportInfo().IsValid();
    }

    void SetAssemblerName(util::StringView assemblerName)
    {
        GetOrCreateHistoryNode()->AsResolvedImportDeclaration()->assemblerName_ = assemblerName;
    }

    const util::StringView &AssemblerName() const
    {
        return GetHistoryNode()->AsResolvedImportDeclaration()->assemblerName_;
    }

    std::string_view ResolvedSource() const
    {
        return ImportInfo().ResolvedSource();
    }

    const util::ImportInfo &ImportInfo() const
    {
        return GetHistoryNode()->AsResolvedImportDeclaration()->importInfo_;
    }

    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

private:
    util::ImportInfo importInfo_;
    util::StringView assemblerName_ {};
};
}  // namespace ark::es2panda::ir

#endif
