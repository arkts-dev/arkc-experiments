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

#include "ir/module/exportSpecifier.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/srcDump.h"
#include "exportNamedDeclaration.h"

namespace ark::es2panda::ir {
void ExportNamedDeclaration::TransformChildren(const NodeTransformer &cb)
{
    for (auto *&spec : VectorIterationGuard(specifiers_)) {
        if (auto *replacement = cb(spec); spec != replacement) {
            spec->SetTransformedNode(replacement);
            ReplaceChild(spec, replacement->AsExportSpecifier());
        }
    }
}

void ExportNamedDeclaration::Iterate(const NodeTraverser &cb) const
{
    for (auto *spec : VectorIterationGuard(specifiers_)) {
        cb(spec);
    }
}

void ExportNamedDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ExportNamedDeclaration"},
                 {"typeOnly", AstDumper::Optional(HasAnyModifier(ModifierFlags::TYPE_ONLY))},
                 {"specifiers", specifiers_}});
}

void ExportNamedDeclaration::Dump(ir::SrcDumper *dumper) const
{
    const auto *prefix = HasAnyModifier(ModifierFlags::TYPE_ONLY) ? "export type { " : "export { ";
    bool first = true;
    for (const auto *spec : specifiers_) {
        if (spec->IsDefaultExport() && dumper->HasDefaultExport()) {
            continue;
        }
        dumper->Add(first ? prefix : ", ");
        first = false;
        spec->Dump(dumper);
    }
    if (!first) {
        dumper->Add(" }");
    }
}

}  // namespace ark::es2panda::ir
