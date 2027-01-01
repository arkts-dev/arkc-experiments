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
#include "ir/ets/reExportDeclaration.h"

#include "ir/astDump.h"
#include "ir/expressions/identifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {

void ReExportDeclaration::TransformChildren(const NodeTransformer &cb)
{
    if (auto *replacement = cb(import_); replacement != import_) {
        import_->SetTransformedNode(replacement);
        import_ = replacement->AsImportDeclaration();
        import_->SetParent(this);
    }
}

void ReExportDeclaration::Iterate(const NodeTraverser &cb) const
{
    cb(import_);
}

void ReExportDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ReExportDeclaration"},
                 {"typeOnly", AstDumper::Optional(HasAnyModifier(ModifierFlags::TYPE_ONLY))},
                 {"ets_import_declarations", Import()}});
}

void ReExportDeclaration::Dump(ir::SrcDumper *dumper) const
{
    auto *importDeclaration = Import();
    const auto &specifiers = importDeclaration->Specifiers();
    if (dumper->IsDeclgen() && specifiers.size() == 1 && specifiers.front()->IsImportNamespaceSpecifier() &&
        specifiers.front()->AsImportNamespaceSpecifier()->Local() == nullptr) {
        // DumpExports writes the names selected by the producer.
        return;
    }
    const bool named = !specifiers.empty() && specifiers.front()->IsImportSpecifier();
    if (named) {
        dumper->BeginForwardingClause();
    }
    dumper->Add(HasAnyModifier(ModifierFlags::TYPE_ONLY) ? "export type " : "export ");
    if (specifiers.size() == 1 &&
        (specifiers[0]->IsImportNamespaceSpecifier() || specifiers[0]->IsImportDefaultSpecifier())) {
        specifiers[0]->Dump(dumper);
    } else {
        dumper->Add("{ ");
        for (auto specifier : specifiers) {
            if (named && specifier->IsImportSpecifier()) {
                auto *item = specifier->AsImportSpecifier();
                dumper->ForwardName(item->Local()->Name().Utf8(), item->Imported()->Name().Utf8());
            }
            specifier->Dump(dumper);
            if (specifier != specifiers.back()) {
                dumper->Add(", ");
            }
        }
        dumper->Add(" }");
    }

    dumper->Add(" from ");
    if (named) {
        dumper->EndForwardingClause();
    }
    importDeclaration->Source()->Dump(dumper);
    dumper->Add(";");
    dumper->Endl();
}

}  // namespace ark::es2panda::ir
