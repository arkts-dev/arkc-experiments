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
#include "checker/types/ets/objectType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/identifier.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importSpecifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/classDeclaration.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/typeNode.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "srcDump.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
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

// Suppressed private declarations leave blank lines. Drop them before
// publishing byte offsets so private edits cannot move public declarations.
static std::string FormatDeclarations(std::string result, std::string_view text, DeclarationIndex &index)
{
    // The end of a namespace follows the ends of its children.
    std::vector<uint32_t *> offsets;
    offsets.reserve((index.members.size() + index.forwards.clauses.size()) * 2U);
    for (auto &range : index.members) {
        offsets.push_back(&range.start);
        offsets.push_back(&range.end);
    }
    for (auto &clause : index.forwards.clauses) {
        offsets.push_back(&clause.start);
        offsets.push_back(&clause.request);
    }
    std::sort(offsets.begin(), offsets.end(), [](auto *a, auto *b) { return *a < *b; });
    size_t next = 0;
    for (size_t start = 0; start < text.size();) {
        auto end = std::min(text.find('\n', start), text.size());
        auto line = text.substr(start, end - start);
        bool blank = line.find_first_not_of(" \t\r") == std::string_view::npos;
        auto at = result.size();
        if (!blank) {
            result.append(line);
            result += '\n';
        }
        while (next < offsets.size() && *offsets[next] <= end) {
            auto &offset = *offsets[next++];
            offset = static_cast<uint32_t>(blank ? at : at + offset - start);
        }
        start = end + 1;
    }
    return result;
}

std::string SrcDumper::Str() const
{
    DeclarationIndex none;
    return IsDeclgen() ? FormatDeclarations({}, ss_.str(), none) : ss_.str();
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

void SrcDumper::DumpDefaultExport()
{
    Add("export default ");
    // The modifier on a local binding can also come from a separate export
    // list. Only a default written on this declaration belongs in its range.
    if (index_ != nullptr) {
        ES2PANDA_ASSERT(!index_->members.empty());
        index_->members.back().defaultExport = true;
    }
    hasDefaultExport_ = true;
}

bool SrcDumper::HasDefaultExport() const noexcept
{
    return IsDeclgen() && hasDefaultExport_;
}

uint32_t SrcDumper::Offset()
{
    return index_ == nullptr ? 0U : static_cast<uint32_t>(ss_.tellp());
}

void SrcDumper::IndexBindings(uint32_t start, Span<AstNode *const> names)
{
    if (index_ == nullptr || names.Empty()) {
        return;
    }
    // Namespace imports introduce module paths, not individual bindings.
    for (auto *item : names) {
        if (!item->IsImportSpecifier() && !item->IsImportDefaultSpecifier()) {
            return;
        }
    }
    auto *owner = names[0]->Parent()->Parent();
    auto &bindings = owner->IsReExportDeclaration() ? index_->forwards : index_->imports;
    bindings.clauses.push_back({start, Offset()});
    auto clause = static_cast<uint32_t>(bindings.clauses.size());
    for (auto *item : names) {
        auto imported = item->IsImportSpecifier() ? item->AsImportSpecifier()->Imported()->Name()
                                                  : compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY;
        bindings.names.try_emplace(ImportBinding(item)->Name().Utf8(), DeclarationIndex::Binding {clause, imported.Utf8()});
    }
}

void SrcDumper::DumpWildcardExports(parser::Program &program)
{
    const auto &stars = program.Exports().wildcards;
    if (stars.empty()) {
        return;
    }
    const auto names = program.Binder()->WildcardExports(&program);
    for (size_t i = 0; i < stars.size(); i++) {
        if (names[i].empty()) {
            continue;
        }
        auto start = Offset();
        Add(stars[i]->Parent()->HasAnyModifier(ModifierFlags::TYPE_ONLY) ? "export type { " : "export { ");
        for (auto name : names[i]) {
            if (name != names[i].front()) {
                Add(", ");
            }
            Add(name.Utf8());
        }
        Add(" } from ");
        if (index_ != nullptr) {
            auto &bindings = index_->forwards;
            bindings.clauses.push_back({start, Offset()});
            auto clause = static_cast<uint32_t>(bindings.clauses.size());
            for (auto name : names[i]) {
                bindings.names.emplace(name.Utf8(), DeclarationIndex::Binding {clause, name.Utf8()});
            }
        }
        stars[i]->Source()->Dump(this);
        Add(";");
        Endl();
    }
}

void SrcDumper::DumpExports(parser::Program &program)
{
    if (dg_ == nullptr) {
        return;
    }
    DumpWildcardExports(program);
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
            if (first) {
                ss_ << (clause->HasAnyModifier(ModifierFlags::TYPE_ONLY) ? "\nexport type { " : "\nexport { ");
                first = false;
            } else {
                ss_ << ", ";
            }
            if (isDefault && !spec->IsDefaultExport()) {
                spec->Local()->Dump(this);
                ss_ << " as default";
            } else {
                spec->Dump(this);
            }
            if (isDefault) {
                hasDefaultExport_ = true;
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

static const ClassDefinition *EnclosingNamespace(const AstNode *decl)
{
    auto *parent = util::Helpers::GetContainingTypeDeclaration(decl->Parent());
    if (parent == nullptr || !parent->IsClassDefinition() || !parent->AsClassDefinition()->IsNamespaceTransformed()) {
        return nullptr;
    }
    return parent->AsClassDefinition();
}

static const Identifier *DeclarationName(const AstNode *node)
{
    if (node->IsClassDeclaration()) {
        node = node->AsClassDeclaration()->Definition();
    }
    if (node->IsTSEnumDeclaration()) {
        return node->AsTSEnumDeclaration()->Key();
    }
    if (node->IsAnnotationDeclaration()) {
        return node->AsAnnotationDeclaration()->GetBaseName();
    }
    if (node->IsClassDefinition()) {
        auto *definition = node->AsClassDefinition();
        return definition->IsGlobal() ? nullptr : definition->Ident();
    }
    if (node->IsTSInterfaceDeclaration()) {
        return node->AsTSInterfaceDeclaration()->Id();
    }
    if (node->IsTSTypeAliasDeclaration()) {
        return node->AsTSTypeAliasDeclaration()->Id();
    }
    if (node->IsMethodDefinition()) {
        return node->AsMethodDefinition()->Id();
    }
    if (node->IsClassProperty()) {
        return node->AsClassProperty()->Id();
    }
    return nullptr;
}

void SrcDumper::DumpDeclaration(const AstNode *node)
{
    auto *id = IsDeclgen() ? DeclarationName(node) : nullptr;
    if (id == nullptr) {
        node->Dump(this);
        return;
    }
    auto *definition = node->IsClassDeclaration() ? node->AsClassDeclaration()->Definition() : node;
    bool isNamespace = definition->IsClassDefinition() && definition->AsClassDefinition()->IsNamespaceTransformed();
    // Namespace paths also reserve runtime record names. Other declarations
    // must have their own export, including an alias in an export list.
    bool isDefault = ir::IsDefaultExported(node) || id->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY;
    if (!isNamespace && !ir::IsExported(node) && !ir::HasExportAlias(node) && !isDefault) {
        return;
    }
    if (index_ == nullptr) {
        node->Dump(this);
        return;
    }
    std::string name(id->Name().Utf8());
    for (auto *owner = EnclosingNamespace(node); owner != nullptr; owner = EnclosingNamespace(owner)) {
        name.insert(0, ".").insert(0, owner->Ident()->Name().Utf8());
    }
    bool record = node->IsClassDeclaration() || node->IsClassDefinition() || node->IsTSInterfaceDeclaration() ||
                  node->IsTSEnumDeclaration() || node->IsAnnotationDeclaration();
    auto &members = index_->members;
    const auto index = members.size();
    members.push_back({std::move(name), static_cast<uint32_t>(ss_.tellp()), 0, 0, ir::IsExported(node), record, false});
    node->Dump(this);
    auto &entry = members[index];
    entry.end = static_cast<uint32_t>(ss_.tellp());
    if (entry.start == entry.end) {
        members.pop_back();
    } else if (isNamespace) {
        entry.subtreeEnd = static_cast<uint32_t>(members.size());
    }
}

void Declgen::CollectImport(const ir::ImportDeclaration *import)
{
    imports_.push_back(import);
}

static std::string ModuleHeader(const parser::Program &program)
{
    std::string header = "'use static'\n\n";
    if (program.HasModuleDeclaration()) {
        header.append("module ").append(program.ModuleName()).append("\n");
    }
    return header;
}

// Keep the names used in declarations and their transitive local types.
// An import used only in an implementation must not invalidate clients.
std::string Declgen::Header(const parser::Program &program, DeclarationIndex *index) const
{
    SrcDumper imports;
    imports.index_ = index;
    imports.Add(ModuleHeader(program));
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
    return imports.Str();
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
    auto *owner = EnclosingModule(id);
    if (!origin->IsImportDeclaration() || owner == nullptr || owner != EnclosingModule(origin)) {
        return nullptr;
    }
    return origin->AsImportDeclaration();
}

void Declgen::Reference(const Identifier *use)
{
    auto *parent = use->Parent();
    // Only lexical uses can require a local declaration or import. The
    // imported side of a re-export belongs to the provider's scope.
    auto role = use->Role();
    if (role == IdentifierRole::BINDING || role == IdentifierRole::SELECTOR ||
        (role == IdentifierRole::IMPORT_EXPORT && (parent == nullptr || !parent->IsExportSpecifier()))) {
        return;
    }
    if (auto *binding = use->Variable(); binding != nullptr && binding->HasFlag(varbinder::VariableFlags::TYPE_PARAMETER)) {
        return;
    }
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
    referencedNames_.emplace(use->Name());
}

static bool NamesDeclaration(const varbinder::Variable *binding, const AstNode *decl)
{
    if (binding == nullptr) {
        return false;
    }
    auto *symbol = binding->Declaration();
    if (symbol->IsModuleNamespaceDecl()) {
        auto *ns = symbol->AsModuleNamespaceDecl()->Namespace();
        return ns != nullptr && ns->Declaration()->Node() == decl;
    }
    const auto *node = symbol->Node();
    if (node == decl) {
        return true;
    }
    if (node == nullptr || !node->IsTSTypeAliasDeclaration()) {
        return false;
    }

    // Substituting a generic alias could permute, add or discard arguments.
    auto *alias = node->AsTSTypeAliasDeclaration();
    auto *type = alias->TypeAnnotation()->TsType();
    return alias->TypeParams() == nullptr && type != nullptr && type->IsObjectType() &&
           type->AsObjectType()->TypeArguments().empty() && type->AsObjectType()->GetDeclNode() == decl;
}

// A qualified spelling must follow public exports of the imported module.
// The declaration can be published under a different name through a facade.
static std::string ExportedName(varbinder::Binder *binder, parser::Program *module, const AstNode *decl,
                                std::string_view local)
{
    // Enumerating bindings to print one inferred type would load every
    // class in the dependency. Select a spelling before resolving it.
    if (auto *index = module->GetImportInfo().Interface()) {
        const auto *owner = EnclosingModule(decl);
        std::string_view spelling;
        if (owner == module) {
            const auto &exports = module->Exports();
            const auto &names = exports.named.direct;
            if (std::binary_search(names.begin(), names.end(), util::StringView(local))) {
                spelling = local;
            }
            for (const auto &[name, alias] : exports.aliases) {
                if (alias.local.Utf8() == local && name != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY &&
                    (spelling.empty() || name.Utf8() < spelling)) {
                    spelling = name.Utf8();
                }
            }
        } else if (owner != nullptr) {
            spelling = index->ForwardedName(owner->ModuleName(), local);
        }
        if (spelling.empty() || !NamesDeclaration(binder->FindNamedExport(module, spelling), decl)) {
            return {};
        }
        return std::string(spelling);
    }
    auto exports = binder->GetNamedExports(module);
    for (auto [name, binding] : exports) {
        if (NamesDeclaration(binding, decl)) {
            return std::string(name.Utf8());
        }
    }
    return {};
}

static bool HasModulePath(const varbinder::Scope *scope, const AstNode *site, const parser::Program *target)
{
    auto path = target->ModuleName();
    auto end = path.find('.');
    auto *binding = scope->FindLexical(path.substr(0, end), site).variable;
    while (binding != nullptr && binding->Declaration()->IsModuleNamespaceDecl()) {
        auto *view = binding->Declaration()->AsModuleNamespaceDecl();
        if (end == std::string_view::npos) {
            return view->Target() == target;
        }
        path.remove_prefix(end + 1);
        end = path.find('.');
        auto next = path.substr(0, end);
        binding = nullptr;
        for (auto *child : view->ChildBindings()) {
            if (child->Name().Utf8() == next) {
                binding = child;
                break;
            }
        }
    }
    return false;
}

// A local declaration can hide both the short name and the root std.
static const char *BuiltinSpelling(const checker::GlobalTypesHolder *globals, const AstNode *decl)
{
    if (!decl->IsClassDefinition()) {
        return nullptr;
    }
    using Id = checker::GlobalTypeId;
    auto id = globals->NameToId(decl->AsClassDefinition()->InternalName());
    if (!id) {
        return nullptr;
    }
    switch (*id) {
        case Id::STRING_BUILTIN:
            return "string";
        case Id::OBJECT_BUILTIN:
            return "object";
        case Id::BIG_INT_BUILTIN:
            return "bigint";
        case Id::BOOLEAN_BUILTIN:
            return "boolean";
        case Id::CHAR_BUILTIN:
            return "char";
        case Id::BYTE_BUILTIN:
            return "byte";
        case Id::SHORT_BUILTIN:
            return "short";
        case Id::INT_BUILTIN:
            return "int";
        case Id::LONG_BUILTIN:
            return "long";
        case Id::FLOAT_BUILTIN:
            return "float";
        case Id::DOUBLE_BUILTIN:
            return "double";
        default:
            return nullptr;
    }
}

std::string Declgen::TypeName(const AstNode *site, const AstNode *decl, std::string_view name)
{
    auto *scope = compiler::NearestScope(site);
    auto lookup = [scope, site](util::StringView spelling) {
        return scope->FindLexical(spelling, site).variable;
    };
    auto *binder = ctx_->GetChecker()->Binder();
    if (decl == nullptr && name == compiler::Signatures::BUILTIN_NEVER_CLASS) {
        // The bottom type is backed by an exported class. It can be named
        // through a qualified path or an import when the short name is hidden.
        auto *prelude = binder->TopScope()->Prelude();
        auto *binding = prelude->FindLocal(name, varbinder::ResolveBindingOptions::ALL);
        if (binding != nullptr) {
            decl = binding->Declaration()->Node();
        }
    }
    if (decl == nullptr) {
        auto *binding = lookup(name);
        if (binding == nullptr || !binding->Declaration()->IsIntrinsicTypeDecl()) {
            ctx_->GetChecker()->LogError(diagnostic::UNNAMEABLE_EXPORT_TYPE, {name}, site->Start());
        }
        return std::string(name);
    }
    if (decl->IsTSTypeParameter()) {
        return std::string(name);
    }
    std::string suffix;
    for (auto *part = decl; part != nullptr; part = EnclosingNamespace(part)) {
        auto shortName = part == decl ? name : part->AsClassDefinition()->Ident()->Name().Utf8();
        if (NamesDeclaration(lookup(shortName), part)) {
            referencedNames_.emplace(shortName);
            return std::string(shortName) + suffix;
        }
        for (auto *import : imports_) {
            for (auto *spec : import->Specifiers()) {
                auto *local = ImportBinding(spec);
                if (local != nullptr && NamesDeclaration(lookup(local->Name()), part)) {
                    referencedNames_.insert(local->Name().Mutf8());
                    return local->Name().Mutf8() + suffix;
                }
            }
        }
        for (auto *import : imports_) {
            const auto &specs = import->Specifiers();
            bool wildcard = specs.size() == 1 && specs[0]->IsImportNamespaceSpecifier();
            if (!wildcard && !import->IsModuleImport()) {
                continue;
            }
            auto *target = binder->GetExternalProgram(import);
            auto exported = ExportedName(binder, target, part, shortName);
            if (exported.empty()) {
                continue;
            }
            if (wildcard) {
                auto key = ImportBinding(specs[0])->Name().Mutf8();
                referencedNames_.insert(key);
                return key + "." + exported + suffix;
            }
            referencedModules_.insert(import);
            return std::string(target->ModuleName()) + "." + exported + suffix;
        }
        suffix = "." + std::string(shortName) + suffix;
    }

    if (auto *root = EnclosingModule(decl)) {
        auto path = root->ModuleName();
        if (ir::IsExported(decl) && HasModulePath(scope, site, root)) {
            return std::string(path) + suffix;
        }
    }
    if (auto *builtin = BuiltinSpelling(ctx_->GetChecker()->GetGlobalTypesHolder(), decl)) {
        auto *binding = lookup(builtin);
        if (binding != nullptr && binding->Declaration()->IsIntrinsicTypeDecl()) {
            return builtin;
        }
    }
    ctx_->GetChecker()->LogError(diagnostic::UNNAMEABLE_EXPORT_TYPE, {name}, site->Start());
    return std::string(name);
}

void Declgen::Dump(ir::SrcDumper *dumper, const checker::Type *type, const AstNode *site)
{
    dumper->Add(checker::TypePrinter::ToString(type, [&](auto name, auto *decl) {
        return TypeName(site, decl, name);
    }));
}

std::string Declgen::Generate(parser::Program &program, DeclarationIndex *index)
{
    SrcDumper dumper(this);
    dumper.index_ = index;
    program.Ast()->Dump(&dumper);
    dumper.DumpExports(program);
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
    if (index == nullptr) {
        return Header(program, nullptr) + dumper.Str();
    }
    return FormatDeclarations(Header(program, index), dumper.ss_.str(), *index);
}

}  // namespace ark::es2panda::ir
