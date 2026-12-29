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
#include "ir/expressions/literals/stringLiteral.h"
#include "importDeclaration.h"

#include "ir/astDump.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {

Identifier *ImportBinding(AstNode *specifier)
{
    if (specifier->IsImportDefaultSpecifier()) {
        return specifier->AsImportDefaultSpecifier()->Local();
    }
    if (specifier->IsImportNamespaceSpecifier()) {
        return specifier->AsImportNamespaceSpecifier()->Local();
    }
    if (specifier->IsImportSpecifier()) {
        auto *named = specifier->AsImportSpecifier();
        return named->Local() == nullptr ? named->Imported() : named->Local();
    }
    return nullptr;  // Recovery node in a malformed import list.
}

void ImportDeclaration::SetSource(StringLiteral *source)
{
    auto newNode = this->AsMutable<ImportDeclaration>();
    newNode->source_ = source;

    if (source != nullptr) {
        source->SetParent(newNode);
    }
}

void ImportDeclaration::TransformChildren(const NodeTransformer &cb)
{
    auto const source = Source();
    if (auto *transformedNode = cb(source); source != transformedNode) {
        source->SetTransformedNode(transformedNode);
        SetSource(transformedNode->AsStringLiteral());
    }

    auto const &specifiers = Specifiers();
    for (size_t index = 0; index < specifiers.size(); ++index) {
        if (auto *transformedNode = cb(specifiers[index]); specifiers[index] != transformedNode) {
            specifiers[index]->SetTransformedNode(transformedNode);
            SetValueSpecifiers(transformedNode, index);
        }
    }
}

void ImportDeclaration::Iterate(const NodeTraverser &cb) const
{
    for (auto *it : VectorIterationGuard(Specifiers())) {
        cb(it);
    }
    auto source = AsMutable<ImportDeclaration>()->source_;
    cb(source);
}

void ImportDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ImportDeclaration"}, {"source", Source()}, {"specifiers", Specifiers()}});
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
    if (specifiers.Empty()) {
        return;
    }
    dumper->Add(IsTypeKind() ? "import type " : "import ");
    if (specifiers.Size() > 1 && specifiers[0]->IsImportDefaultSpecifier() &&
        !specifiers[1]->IsImportDefaultSpecifier()) {
        specifiers[0]->Dump(dumper);
        dumper->Add(", ");
        specifiers = specifiers.SubSpan(1);
    }
    if (specifiers.Size() == 1 && !specifiers[0]->IsImportSpecifier()) {
        specifiers[0]->Dump(dumper);
    } else {
        dumper->Add("{ ");
        for (size_t i = 0; i < specifiers.Size(); ++i) {
            if (i != 0) {
                dumper->Add(", ");
            }
            if (specifiers[i]->IsImportDefaultSpecifier()) {
                dumper->Add("default as ");
            }
            specifiers[i]->Dump(dumper);
        }
        dumper->Add(" }");
    }

    dumper->Add(" from ");
    Source()->Dump(dumper);
    dumper->Add(";");
    dumper->Endl();
}

void ImportDeclaration::EmplaceSpecifiers(AstNode *source)
{
    auto newNode = this->AsMutable<ImportDeclaration>();
    newNode->specifiers_.emplace_back(source);
}

void ImportDeclaration::ClearSpecifiers()
{
    auto newNode = this->AsMutable<ImportDeclaration>();
    newNode->specifiers_.clear();
}

void ImportDeclaration::SetValueSpecifiers(AstNode *source, size_t index)
{
    auto newNode = this->AsMutable<ImportDeclaration>();
    auto &arenaVector = newNode->specifiers_;
    ES2PANDA_ASSERT(arenaVector.size() > index);
    arenaVector[index] = source;
}

[[nodiscard]] ArenaVector<AstNode *> &ImportDeclaration::SpecifiersForUpdate()
{
    auto newNode = this->AsMutable<ImportDeclaration>();
    return newNode->specifiers_;
}

}  // namespace ark::es2panda::ir
