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

#include "ir/astNode.h"
#include "importDeclaration.h"

#include "ir/astDump.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/srcDump.h"
#include "parser/program/program.h"

namespace ark::es2panda::ir {

void ModuleName::Dump(AstDumper *dumper) const
{
    dumper->Add({{"type", "ModuleName"}, {"name", name_}});
}

void ModuleName::Dump(SrcDumper *dumper) const
{
    dumper->Add(name_.Utf8());
}

Identifier *ImportBinding(AstNode *specifier)
{
    if (specifier->IsImportDefaultSpecifier()) {
        return specifier->AsImportDefaultSpecifier()->Local();
    }
    if (specifier->IsImportNamespaceSpecifier()) {
        return specifier->AsImportNamespaceSpecifier()->Local();
    }
    if (specifier->IsImportSpecifier()) {
        return specifier->AsImportSpecifier()->Local();
    }
    return nullptr;  // Recovery node in a malformed import list.
}

void ImportDeclaration::TransformChildren(const NodeTransformer &cb)
{
    if (auto *replacement = cb(source_); replacement != source_) {
        source_->SetTransformedNode(replacement);
        ES2PANDA_ASSERT(replacement->IsModuleName() || replacement->IsStringLiteral());
        source_ = replacement;
        source_->SetParent(this);
    }
    for (auto *&spec : specifiers_) {
        if (auto *replacement = cb(spec); replacement != spec) {
            spec->SetTransformedNode(replacement);
            spec = replacement;
            spec->SetParent(this);
        }
    }
}

util::StringView ImportDeclaration::SimpleModuleName() const
{
    if (!IsModuleImport() || Target() == nullptr || !Target()->HasModuleDeclaration()) {
        return util::StringView {};
    }
    auto name = Target()->ModuleName();
    return name.find('.') == std::string_view::npos ? util::StringView(name) : util::StringView {};
}

void ImportDeclaration::Iterate(const NodeTraverser &cb) const
{
    for (auto *it : VectorIterationGuard(Specifiers())) {
        cb(it);
    }
    cb(source_);
}

void ImportDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ImportDeclaration"},
                 {"source", Source()},
                 {"module", AstDumper::Optional(IsModuleImport())},
                 {"typeOnly", AstDumper::Optional(importKinds_ == ImportKinds::TYPES)},
                 {"specifiers", Specifiers()}});
}

void ImportDeclaration::Dump(ir::SrcDumper *dumper) const
{
    if (dumper->IsDeclgen()) {
        dumper->GetDeclgen()->CollectImport(this);
        return;
    }
    DumpImport(dumper, Span(Specifiers()));
}

void ImportDeclaration::DumpImport(SrcDumper *dumper, Span<AstNode *const> specifiers) const
{
    if (IsModuleImport()) {
        dumper->Add("import module ");
        Source()->Dump(dumper);
        dumper->Add(";");
        dumper->Endl();
        return;
    }
    if (specifiers.Empty()) {
        return;
    }
    const auto start = dumper->Offset();
    auto bindings = specifiers;
    dumper->Add(importKinds_ == ImportKinds::TYPES ? "import type " : "import ");
    // A marked default inside braces cannot move ahead of the list. That would
    // change 'type' from a modifier of one binding to a modifier of the clause.
    const bool bareDefault =
        specifiers[0]->IsImportDefaultSpecifier() && !specifiers[0]->HasAnyModifier(ModifierFlags::TYPE_ONLY);
    if (specifiers.Size() > 1 && bareDefault && !specifiers[1]->IsImportDefaultSpecifier()) {
        specifiers[0]->Dump(dumper);
        dumper->Add(", ");
        specifiers = specifiers.SubSpan(1);
    }
    if (specifiers.Size() == 1 && !specifiers[0]->IsImportSpecifier() &&
        !specifiers[0]->HasAnyModifier(ModifierFlags::TYPE_ONLY)) {
        specifiers[0]->Dump(dumper);
    } else {
        dumper->Add("{ ");
        for (size_t i = 0; i < specifiers.Size(); ++i) {
            if (i != 0) {
                dumper->Add(", ");
            }
            if (specifiers[i]->IsImportDefaultSpecifier()) {
                const bool typeOnly = specifiers[i]->HasAnyModifier(ModifierFlags::TYPE_ONLY);
                dumper->Add(typeOnly ? "type default as " : "default as ");
            }
            specifiers[i]->Dump(dumper);
        }
        dumper->Add(" }");
    }

    dumper->Add(" from ");
    dumper->IndexBindings(start, bindings);
    Source()->Dump(dumper);
    dumper->Add(";");
    dumper->Endl();
}

}  // namespace ark::es2panda::ir
