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

#include "ir/astNode.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/srcDump.h"
#include "ir/statement.h"
#include "ir/ets/reExportDeclaration.h"
#include "checker/checker.h"
#include "ir/astDump.h"

namespace ark::es2panda::ir {

void ReExportDeclaration::SetResolvedImportDeclarations(ResolvedImportDeclaration *etsImportDeclarations)
{
    this->GetOrCreateHistoryNodeAs<ReExportDeclaration>()->etsImportDeclarations_ = etsImportDeclarations;
}

ReExportDeclaration::ReExportDeclaration(ResolvedImportDeclaration *etsImportDeclarations,
                                         const std::vector<std::string> &userPaths, util::StringView programPath,
                                         ArenaAllocator *allocator)
    : Statement(AstNodeType::REEXPORT_STATEMENT),
      etsImportDeclarations_(etsImportDeclarations),
      userPaths_(allocator->Adapter()),
      programPath_(programPath)
{
    for (const auto &path : userPaths) {
        userPaths_.emplace_back(util::UString(path, allocator).View());
    }
}

void ReExportDeclaration::TransformChildren(const NodeTransformer &cb, std::string_view const transformationName)
{
    auto const etsImportDecl = GetResolvedImportDeclarations();
    if (etsImportDecl != nullptr) {
        if (auto *transformedNode = cb(etsImportDecl); etsImportDecl != transformedNode) {
            etsImportDecl->SetTransformedNode(transformationName, transformedNode);
            SetResolvedImportDeclarations(transformedNode->AsResolvedImportDeclaration());
        }
    }
}

void ReExportDeclaration::Iterate(const NodeTraverser &cb) const
{
    GetResolvedImportDeclarations()->Iterate(cb);
}

void ReExportDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ReExportDeclaration"}, {"ets_import_declarations", GetResolvedImportDeclarations()}});
}

void ReExportDeclaration::Dump([[maybe_unused]] ir::SrcDumper *dumper) const
{
    auto importDeclaration = GetResolvedImportDeclarations();
    const auto &specifiers = importDeclaration->Specifiers();
    dumper->Add("export ");
    if (specifiers.size() == 1 &&
        (specifiers[0]->IsImportNamespaceSpecifier() || specifiers[0]->IsImportDefaultSpecifier())) {
        specifiers[0]->Dump(dumper);
    } else {
        dumper->Add("{ ");
        for (auto specifier : specifiers) {
            specifier->Dump(dumper);
            if (specifier != specifiers.back()) {
                dumper->Add(", ");
            }
        }
        dumper->Add(" }");
    }

    dumper->Add(" from ");
    importDeclaration->Source()->Dump(dumper);
    dumper->Add(";");
    dumper->Endl();
}



}  // namespace ark::es2panda::ir
