/**
 * Copyright (c) 2023-2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IR_RE_EXPORT_DECLARATION_H
#define ES2PANDA_IR_RE_EXPORT_DECLARATION_H

#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/module/importDeclaration.h"
#include "util/importPathManager.h"
#include "varbinder/binder.h"

namespace ark::es2panda::ir {

class ReExportDeclaration final : public Statement {
public:
    explicit ReExportDeclaration(ResolvedImportDeclaration *etsImportDeclarations,
                                 const std::vector<std::string> &userPaths, util::StringView programPath,
                                 ArenaAllocator *allocator);

    ResolvedImportDeclaration *GetResolvedImportDeclarations() const
    {
        return AsMutable<ReExportDeclaration>()->etsImportDeclarations_;
    }

    ResolvedImportDeclaration *GetResolvedImportDeclarations()
    {
        return AsMutable<ReExportDeclaration>()->etsImportDeclarations_;
    }

    const ArenaVector<util::StringView> &GetUserPaths() const
    {
        return AsMutable<ReExportDeclaration>()->userPaths_;
    }

    util::StringView const &GetProgramPath() const
    {
        return AsMutable<ReExportDeclaration>()->programPath_;
    }

    void TransformChildren(const NodeTransformer &cb) override;

    void Iterate(const NodeTraverser &cb) const override;

    void Dump(ir::AstDumper *dumper) const override;
    void Dump(ir::SrcDumper *dumper) const override;



    void Accept(ASTVisitorT *v) override
    {
        v->Accept(this);
    }

protected:
    void SetResolvedImportDeclarations(ResolvedImportDeclaration *etsImportDeclarations);

private:
    // NOTE(rsipka): this should use a singular name
    ResolvedImportDeclaration *etsImportDeclarations_;
    ArenaVector<util::StringView> userPaths_;
    util::StringView programPath_;
};
}  // namespace ark::es2panda::ir

#endif
