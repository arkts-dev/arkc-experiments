/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#include "checker/checker.h"
#include "checker/typePrinter.h"
#include "checker/types/type.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/identifier.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/typeNode.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "srcDump.h"
#include "util/helpers.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <set>

namespace ark::es2panda::ir {

std::string SrcDumper::DumpEtsSrc(const AstNode *classInstance)
{
    SrcDumper dumper {};
    classInstance->Dump(&dumper);
    return dumper.Str();
}

SrcDumper::SrcDumper(Declgen *dg) : dg_(dg) {}
void SrcDumper::IncrIndent()
{
    indent_ += "  ";
}

void SrcDumper::DecrIndent()
{
    ES2PANDA_ASSERT(indent_.size() >= 2U);
    indent_.resize(indent_.size() - 2U);
}

// NOTE: `num` argument is unsed, should be deleted once bindings are no longer hardcoded (never?)
void SrcDumper::Endl([[maybe_unused]] size_t num)
{
    ss_ << '\n';
    ss_ << indent_;
}

static bool OnlySpaces(const std::string &s)
{
    for (char c : s) {
        if (std::isspace(c) == 0) {
            return false;
        }
    }
    return true;
}
static std::stringstream NormalizeStream(std::stringstream &iss)
{
    std::stringstream oss;
    std::string line;
    bool lastWasEmpty = false;
    while (std::getline(iss, line)) {
        if (OnlySpaces(line)) {
            if (!lastWasEmpty) {
                oss << std::endl;
                lastWasEmpty = true;
            }
        } else {
            oss << line << std::endl;
            lastWasEmpty = false;
        }
    }
    return oss;
}

std::string SrcDumper::Str() const
{
    // NOTE: at first place we should not print extra indentations and newlines
    // NOTE: should we normalize for all calls?
    if (IsDeclgen()) {
        std::stringstream ss;
        // NOTE: copy stream to save constness of Str() method (used in plugins)
        ss << ss_.rdbuf();
        ss = NormalizeStream(ss);
        return ss.str();
    }
    return ss_.str();
}

void SrcDumper::Add(std::string_view const str)
{
    ss_ << str;
}

void SrcDumper::Add(char ch)
{
    ss_ << ch;
}

void SrcDumper::Add(int8_t i)
{
    ss_ << static_cast<int32_t>(i);
}

void SrcDumper::Add(int16_t i)
{
    ss_ << i;
}

void SrcDumper::Add(int32_t i)
{
    ss_ << i;
}

void SrcDumper::Add(int64_t l)
{
    ss_ << l;
}

void SrcDumper::Add(float f)
{
    ss_ << f;
}

void SrcDumper::Add(double d)
{
    ss_ << d;
}

bool SrcDumper::IsDeclgen() const
{
    return GetDeclgen() != nullptr;
}

Declgen *SrcDumper::GetDeclgen() const
{
    return dg_;
}

void SrcDumper::SetDefaultExport() noexcept
{
    hasDefaultExport_ = true;
}

bool SrcDumper::HasDefaultExport() const noexcept
{
    return IsDeclgen() && hasDefaultExport_;
}

void SrcDumper::DumpExports(const parser::Program &program)
{
    if (dg_ == nullptr) {
        return;
    }
    // A local declaration already prints its named export. Lists still need
    // to publish aliases, imported bindings and the second name of a default.
    std::set<util::StringView> emitted;
    for (auto *clause : program.Exports().named.clauses) {
        if (!clause->IsExportNamedDeclaration()) {
            continue;
        }
        bool first = true;
        for (auto *spec : clause->AsExportNamedDeclaration()->Specifiers()) {
            auto source = spec->Local()->Name();
            auto name = spec->Exported()->Name();
            bool isDefault = spec->IsDefaultExport() || ir::IsDefaultExported(clause);
            if (isDefault) {
                if (HasDefaultExport()) {
                    continue;
                }
            } else {
                auto const &alias = program.Exports().aliases.at(name);
                if ((source == name && alias.importSpecifier == nullptr) || !emitted.insert(name).second) {
                    continue;
                }
            }
            ss_ << (first ? "\nexport { " : ", ");
            first = false;
            if (isDefault && !spec->IsDefaultExport()) {
                spec->Local()->Dump(this);
                ss_ << " as default";
            } else {
                spec->Dump(this);
            }
            if (isDefault) {
                SetDefaultExport();
            }
        }
        if (!first) {
            ss_ << " };";
        }
    }
    auto name = program.Exports().defaultName;
    if (!HasDefaultExport() && !name.Empty()) {
        ss_ << "\nexport { " << name << " as default };";
    }
}

struct PostDumper final {
    explicit PostDumper(SrcDumper *dumper) : dumper_ {dumper} {}

    void operator()(const ir::AstNode *node)
    {
        auto guard = dumper_->GetDeclgen()->BuildPostDumpIndirectDepsPhaseLockGuard();
        dumper_->GetDeclgen()->SetPostDumpIndirectDepsPhase();
        auto namespacesCount = ReconstructNamespaces(node);
        node->Dump(dumper_);
        DestroyNamespaces(namespacesCount);
    }

    size_t ReconstructNamespaces(const ir::AstNode *node)
    {
        std::vector<const ir::ClassDefinition *> nsChain;

        auto getImmediateNamespace = [](const ir::AstNode *n) {
            auto classDef = ark::es2panda::util::Helpers::FindAncestorGivenByType(n, ir::AstNodeType::CLASS_DEFINITION);
            if ((classDef != nullptr) && classDef->AsClassDefinition()->IsNamespaceTransformed()) {
                return classDef;
            }
            return static_cast<const ir::AstNode *>(nullptr);
        };
        for (auto classDef = getImmediateNamespace(node); classDef != nullptr;
             classDef = getImmediateNamespace(classDef)) {
            ES2PANDA_ASSERT(classDef->AsClassDefinition()->IsNamespaceTransformed());
            nsChain.push_back(classDef->AsClassDefinition());
        }

        for (auto it = nsChain.rbegin(); it != nsChain.rend(); ++it) {
            auto ns = *it;
            if (ir::IsExported(ns)) {
                dumper_->Add("export ");
            }
            dumper_->Add("namespace " + ns->Ident()->Name().Mutf8() + " {");
        }
        dumper_->Add('\n');
        return nsChain.size();
    }

    void DestroyNamespaces(size_t namespacesCount)
    {
        std::string nsClose(namespacesCount, '}');
        nsClose += '\n';
        dumper_->Add(nsClose);
    }

    void operator()([[maybe_unused]] std::monostate /*unused*/)
    {
        ES2PANDA_UNREACHABLE();
    }

private:
    // CC-OFFNXT(G.NAM.03-CPP) project codestyle
    SrcDumper *dumper_ {};
};

void Declgen::CollectImport(const ir::ImportDeclaration *import)
{
    imports_.push_back(import);
}

static auto AstFromType(Declgen *dg, const checker::Type *type)
{
    ES2PANDA_ASSERT(type != nullptr);
    auto typeStr = checker::TypePrinter::ToString(type);
    auto *parser = dg->GetCtx()->parser;
    return parser->ParseTypeFragment(typeStr);
}

static std::string ModuleHeader(const parser::Program &program)
{
    std::string header = "'use static'\n\n";
    if (program.HasModuleDeclaration()) {
        header.append("module ").append(program.ModuleName()).append("\n");
    }
    return header;
}

std::string Declgen::Header(const parser::Program &program) const
{
    auto header = ModuleHeader(program);
    if (!imports_.empty()) {
        header += '\n';
        for (auto *import : imports_) {
            header += SrcDumper::DumpEtsSrc(import);
        }
    }
    return header;
}

// Keep the names used in declarations and their transitive local types.
// An import used only in an implementation must not invalidate clients.
std::string Declgen::DeclarationHeader(const parser::Program &program) const
{
    SrcDumper imports;
    std::vector<AstNode *> bindings;
    for (const auto *import : imports_) {
        bindings.clear();
        for (auto *specifier : import->Specifiers()) {
            const auto *binding = ImportBinding(specifier);
            if (binding == nullptr || referencedNames_.count(std::string(binding->Name())) != 0) {
                bindings.push_back(specifier);
            }
        }
        import->DumpImport(&imports, Span<AstNode *const>(bindings));
    }
    return ModuleHeader(program) + imports.Str();
}

// Only a directly imported module can supply this path. An alias
// followed into another program must keep its local spelling instead.
static const ImportDeclaration *ModuleImport(const Identifier *id)
{
    auto *binding = id->Variable();
    if (binding == nullptr || binding->Declaration() == nullptr || !binding->Declaration()->IsModuleNamespaceDecl()) {
        return nullptr;
    }
    auto *view = binding->Declaration()->AsModuleNamespaceDecl();
    auto *base = view->Namespace();
    if (base == nullptr && view->Target() == nullptr) {
        return nullptr;  // A structural prefix has no dependency of its own.
    }
    auto *origin = base != nullptr ? base->Declaration()->Node() : view->Node();
    if (!origin->IsImportDeclaration() || id->Program() == nullptr ||
        id->Program()->ModuleRoot() != origin->Program()) {
        return nullptr;
    }
    return origin->AsImportDeclaration();
}

void Declgen::Reference(SrcDumper *dumper, const Identifier *use)
{
    auto *parent = use->Parent();
    if (parent != nullptr && parent->IsTypeReference()) {
        auto *type = parent->AsTypeReference();
        if (type->BaseName() != use) {
            return;  // Only the first identifier is a lexical reference.
        }
        // A direct child import supplies its complete path, even if the
        // parent module is also available to the implementation.
        auto qualifiers = type->Qualifiers();
        for (size_t i = qualifiers.Size(); i > 0; --i) {
            if (auto *import = ModuleImport(qualifiers[i - 1])) {
                referencedModules_.insert(import);
                return;
            }
        }
    } else if (auto *import = ModuleImport(use)) {
        referencedModules_.insert(import);
        return;
    }
    PushTask([this, dumper, key = std::string(use->Name())] { DumpNode(dumper, key); });
}

void Declgen::DumpNode(SrcDumper *dumper, const std::string &key)
{
    referencedNames_.insert(key);
    auto it = unExportNode_.find(key);
    if (it == unExportNode_.end()) {
        return;
    }

    NodeVariant node = it->second;
    unExportNode_.erase(it);

    std::visit(PostDumper {dumper}, node);
}

void Declgen::Dump(ir::SrcDumper *dumper, const checker::Type *type)
{
    AstFromType(this, type)->Dump(dumper);
}

void Declgen::Run()
{
    while (!taskQueue_.empty()) {
        auto task = std::move(taskQueue_.front());
        taskQueue_.pop();
        task();
    }

    // Sibling paths may have the same first identifier. Only a selected
    // module or an explicit export of it belongs in the declaration header.
    auto unused = [this](const ImportDeclaration *import) {
        if (import->IsModuleImport()) {
            return referencedModules_.count(import) == 0;
        }
        const auto &specs = import->Specifiers();
        if (specs.size() != 1 || !specs[0]->IsImportNamespaceSpecifier()) {
            return false;
        }
        auto *local = ImportBinding(specs[0]);
        return local != nullptr && referencedNames_.count(std::string(local->Name())) == 0;
    };
    imports_.erase(std::remove_if(imports_.begin(), imports_.end(), unused), imports_.end());
}

}  // namespace ark::es2panda::ir
