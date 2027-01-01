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

#include "varbinder/binder.h"

#include "checker/checker.h"
#include "checker/types/globalTypesHolder.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/keywords.h"
#include "generated/signatures.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/ets/module.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDeclaration.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/classDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "schemaMetadataGenerated.h"
#include "util/helpers.h"
#include "util/projectSources.h"
#include "varbinder/earlyTypeLookup.h"

#include <algorithm>
#include <iterator>
#include <map>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::varbinder {

void Binder::ThrowRedeclarationError(const lexer::SourcePosition &pos, const Variable *const var,
                                     const Variable *const variable, util::StringView localName)
{
    const bool isNamespace = var->Declaration()->Node()->IsClassDefinition() &&
                             var->Declaration()->Node()->AsClassDefinition()->IsNamespaceTransformed();
    const auto type = isNamespace                                       ? "Namespace"
                      : var->Declaration()->Node()->IsClassDefinition() ? "Class"
                      : var->Declaration()->IsFunctionDecl()            ? "Function"
                                                                        : "Variable";

    if (variable->Declaration()->Type() == var->Declaration()->Type()) {
        ThrowError(pos, diagnostic::DUPLICATE_IMPORTED_DECLARATION, {type, localName});
    } else {
        ThrowError(pos, diagnostic::IMPORT_DECLARATION_KIND_CONFLICT, {type, localName});
    }
}

template <typename Visitor>
static void ForEachExportedType(const parser::Program *program, Visitor visit)
{
    auto *scope = program->GlobalScope();
    for (const auto &[name, var] : scope->Bindings()) {
        auto *node = var->Declaration()->Node();
        if (!util::Helpers::IsGlobalVar(var) && !scope->IsForeignBinding(name) && ir::IsExported(node)) {
            visit(name, var);
        }
    }
}

static Variable *FindModuleBinding(parser::Program *program, util::StringView name, const ir::AstNode *alias = nullptr)
{
    if (program->Declarations() != nullptr) {
        compiler::ScopesInitPhase::LoadDeclaration(program->GlobalClassScope(), name);
    }
    if (alias != nullptr) {
        // An export list can name an explicit import, but not a name from the prelude.
        auto const &bindings = program->GlobalScope()->Bindings();
        if (auto it = bindings.find(name); it != bindings.end()) {
            auto *decl = it->second->Declaration();
            if (decl->IsModuleNamespaceDecl()) {
                auto *path = decl->AsModuleNamespaceDecl();
                // Export the module itself, never the importing unit's additional paths.
                return path->Target() != nullptr ? it->second : path->Namespace();
            }
            return it->second;
        }
    }
    auto *global = program->GlobalClassScope();
    const Scope *scopes[] = {program->GlobalScope(), global->StaticMethodScope(), global->StaticDeclScope(),
                             global->StaticFieldScope()};
    for (const auto *scope : scopes) {
        const auto &bindings = scope->Bindings();
        if (auto it = bindings.find(name); it != bindings.end()) {
            if (scope == program->GlobalScope() && program->GlobalScope()->IsForeignBinding(name)) {
                continue;
            }
            return it->second;
        }
    }
    return nullptr;
}

Variable *Binder::FindDefaultExport(parser::Program *program)
{
    auto name = program->Exports().defaultName;
    return FindModuleBinding(program, name.Empty() ? compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY : name);
}

using ExportBindings = std::map<util::StringView, Variable *>;

struct ModulePath;

template <typename Entry>
static util::StringView ImportedName(const Entry *entry)
{
    auto *name = entry->imported() == nullptr ? entry->name() : entry->imported();
    return util::StringView(name->string_view());
}

// Only the import pass shares this lookup across modules. Local imports can
// still acquire bindings during that pass, so an alias is always followed
// afresh. Plain wildcard paths depend only on the declared exports.
struct Binder::ExportLookup {
    explicit ExportLookup(Binder *owner) : binder(owner) {}

    std::pair<Variable *, bool> Find(parser::Program *program, util::StringView name, size_t *firstEdge = nullptr);

    Variable *FindPublic(parser::Program *program, util::StringView name)
    {
        auto [variable, explicitExport] = Find(program, name);
        if (variable == nullptr || (!explicitExport && !ir::IsExported(variable->Declaration()->Node()))) {
            return nullptr;
        }
        return variable;
    }

    void Validate(const parser::ModuleExports::Named &named, const ClassScope *ns = nullptr);
    void ValidateForwarded(ExportBindings &exported, const ir::ReExportDeclaration *clause);
    template <class Visit>
    void VisitNames(parser::Program *target, Visit visit);

    void InstallImports(GlobalScope *scope, parser::Program *program);
    Variable *PublicMember(LocalVariable *owner, util::StringView name);
    LocalVariable *ResolvePath(GlobalScope *scope, const ModulePath &path, Variable *existing);

    struct Wildcards {
        std::vector<parser::Program *> targets;
        std::unordered_map<util::StringView, Variable *> resolved;
    };

    Wildcards &GetWildcards(parser::Program *program)
    {
        auto [it, inserted] = wildcards.try_emplace(program);
        auto &result = it->second;
        if (inserted) {
            for (auto *edge : program->Exports().wildcards) {
                result.targets.push_back(binder->GetExternalProgram(edge));
            }
        }
        return result;
    }

    Binder *binder;
    std::unordered_map<parser::Program *, Wildcards> wildcards;
};

// A re-export changes the requested name only on its own edge. Reaching the
// same module with a different name can still lead to a distinct declaration.
// Lookup must never install bindings in an intermediate module.
std::pair<Variable *, bool> Binder::ExportLookup::Find(parser::Program *program, util::StringView name, size_t *firstEdge)
{
    struct Request {
        parser::Program *target;
        util::StringView imported;
        bool explicitExport;
        size_t first;
        const Metadata::ReExport *published;
    };
    std::vector<Request> pending;
    size_t next = 0;
    size_t first = 0;
    const Metadata::ReExport *published = nullptr;
    auto apply = [&](Variable *variable) {
        return published == nullptr ? variable : binder->GetContext()->GetChecker()->PublishedBinding(published, variable);
    };
    std::set<std::pair<parser::Program *, util::StringView>> visited;
    Wildcards *root = nullptr;
    // A private or default declaration is useful for a missing import diagnostic,
    // but does not hide a public name forwarded by a wildcard.
    Variable *hidden = nullptr;
    bool reexport = false;
    while (program != nullptr) {
        const auto &aliases = program->Exports().aliases;
        auto found = aliases.find(name);
        const auto *alias = found == aliases.end() ? nullptr : found->second.declaration;
        auto *module = program->GetImportInfo().Interface();
        auto *entry = module == nullptr ? nullptr : module->FindReExport(name.Utf8());
        auto *index = program->Declarations();
        bool indexed = entry != nullptr && entry->clause() != 0 && index != nullptr;
        if (alias != nullptr || indexed) {
            root = nullptr;
            // A newly built facade inherits the first published overload
            // set on this route, even through an intervening source alias.
            if (published == nullptr) {
                published = entry;
            }
        }
        if (alias != nullptr && alias->IsImportNamespaceSpecifier()) {
            auto *binding = alias->AsImportNamespaceSpecifier()->Local()->Variable();
            return {apply(binding), true};
        }
        bool forwarded = indexed || (alias != nullptr && alias->IsImportDeclaration());
        auto local = alias == nullptr ? name : found->second.local;
        auto *spec = alias == nullptr ? nullptr : found->second.importSpecifier;
        auto *named = index != nullptr && alias != nullptr && alias->IsExportNamedDeclaration()
                          ? module->FindImport(local.Utf8())
                          : nullptr;
        bool imported = spec != nullptr && !spec->IsImportNamespaceSpecifier() && !spec->IsImportDeclaration();
        // A bound import is sufficient for ordinary lookup. To publish a
        // route, follow it to the declaration even if it is already bound.
        auto *variable = forwarded || named != nullptr || (firstEdge != nullptr && imported)
                             ? nullptr
                             : FindModuleBinding(program, local, alias);
        if (variable == nullptr && !forwarded && local == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
            variable = FindDefaultExport(program);
        }
        if (variable != nullptr) {
            if (alias != nullptr || ir::IsExported(variable->Declaration()->Node()) ||
                name == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
                if (root != nullptr) {
                    root->resolved.emplace(name, variable);
                }
                return {apply(variable), reexport || alias != nullptr};
            }
            if (visited.empty()) {
                hidden = variable;
            }
        }
        if (alias == nullptr && name != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY &&
            !program->Exports().wildcards.empty() && visited.emplace(program, name).second) {
            auto &stars = GetWildcards(program);
            if (visited.size() == 1) {
                root = &stars;
                if (auto match = root->resolved.find(name); match != root->resolved.end()) {
                    return {match->second, false};
                }
            }
            for (size_t i = 0; i < stars.targets.size(); ++i) {
                pending.push_back({stars.targets[i], name, reexport, visited.size() == 1 ? i : first, published});
            }
        } else if ((alias != nullptr || indexed) && visited.emplace(program, name).second) {
            if (indexed || named != nullptr) {
                auto clause = indexed ? entry->clause() : named->clause();
                auto request = index->requests[clause - 1U];
                auto *target = binder->ResolveProvider(request.target, request.source->Start());
                auto source = indexed ? ImportedName(entry) : ImportedName(named);
                pending.push_back({target, source, true, first, published});
            } else if (forwarded) {
                auto *target = binder->GetExternalProgram(alias->AsImportDeclaration());
                pending.push_back({target, local, true, first, published});
            } else if (imported) {
                auto source = spec->IsImportDefaultSpecifier() ? compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY
                                                               : spec->AsImportSpecifier()->Imported()->Name();
                auto *target = binder->GetExternalProgram(spec->Parent()->AsImportDeclaration());
                pending.push_back({target, source, true, first, published});
            }
        }
        while (next < pending.size() && pending[next].target == nullptr) {
            ++next;
        }
        if (next == pending.size()) {
            break;
        }
        const auto &request = pending[next++];
        program = request.target;
        name = request.imported;
        reexport = request.explicitExport;
        first = request.first;
        published = request.published;
        if (firstEdge != nullptr) {
            *firstEdge = first;
        }
    }
    return {hidden, false};
}

// Collect requests before resolving any prefix. In particular, a parent
// imported later must supply exactly the same members as one imported first.
struct ModulePath {
    using Forest = std::map<util::StringView, ModulePath>;

    static void Add(Forest &roots, parser::Program *program, ir::AstNode *origin)
    {
        auto qualified = program->ModuleName();
        auto *level = &roots;
        for (size_t start = 0;;) {
            auto end = qualified.find('.', start);
            auto component = qualified.substr(start, end - start);
            auto &path = (*level)[component];
            path.name = component;
            path.fullName = qualified.substr(0, end);
            if (origin->IsImportDeclaration()) {
                path.request = origin->AsImportDeclaration();
            }
            if (path.origin == nullptr) {
                path.origin = origin;
            }
            if (end == std::string_view::npos) {
                if (path.target == nullptr) {
                    path.origin = origin;
                    path.target = program;
                }
                return;
            }
            start = end + 1;
            level = &path.children;
        }
    }

    util::StringView name;
    util::StringView fullName;
    ir::ImportDeclaration *request {};
    ir::AstNode *origin {};
    parser::Program *target {};
    Forest children;
};

static LocalVariable *NewModuleBinding(Binder *binder, GlobalScope *scope, const ModulePath &path,
                                       parser::Program *target, ModuleNamespaceDecl::Children children = {},
                                       LocalVariable *base = nullptr)
{
    auto *arena = binder->Allocator();
    auto *decl = arena->New<ModuleNamespaceDecl>(path.name, path.origin, path.fullName, target, children, base);
    auto *binding = arena->New<LocalVariable>(decl, VariableFlags::READONLY | VariableFlags::NAMESPACE);
    binding->SetScope(scope);
    return binding;
}

static parser::Program *ModuleTarget(const Variable *binding)
{
    if (binding == nullptr || !binding->Declaration()->IsModuleNamespaceDecl()) {
        return nullptr;
    }
    return binding->Declaration()->AsModuleNamespaceDecl()->Target();
}

Variable *Binder::ExportLookup::PublicMember(LocalVariable *owner, util::StringView name)
{
    if (owner == nullptr) {
        return nullptr;
    }
    if (auto *module = ModuleTarget(owner)) {
        return FindPublic(module, name);
    }
    auto *ns = owner->Declaration()->Node()->AsClassDefinition();
    binder->BindNamespace(ns);
    auto *member = ns->Scope()->FindLocal(name, ResolveBindingOptions::ALL);
    return member != nullptr && ir::IsExported(member->Declaration()->Node()) ? member : nullptr;
}

// Record names are assigned later. Compare the declaring owners directly
// so a forwarded namespace cannot acquire a child under an unrelated name.
static bool DefinesNamespace(const ir::AstNode *node, std::string_view path)
{
    if (!node->IsClassDefinition() || !node->AsClassDefinition()->IsNamespaceTransformed()) {
        return false;
    }
    for (auto *owner = node; owner != nullptr; owner = owner->Parent()) {
        if (owner->IsProgram()) {
            return path == owner->AsModule()->Program()->ModuleName();
        }
        if (!owner->IsClassDefinition() || owner->AsClassDefinition()->IsGlobal()) {
            continue;
        }
        auto end = path.rfind('.');
        if (end == std::string_view::npos ||
            path.substr(end + 1) != owner->AsClassDefinition()->Ident()->Name().Utf8()) {
            return false;
        }
        path = path.substr(0, end);
    }
    return false;
}

LocalVariable *Binder::ExportLookup::ResolvePath(GlobalScope *scope, const ModulePath &path, Variable *existing)
{
    LocalVariable *base = nullptr;
    if (existing != nullptr) {
        // Only a definition at this very prefix can contribute children.
        auto *module = ModuleTarget(existing);
        auto *node = existing->Declaration()->Node();
        bool const sameModule = module != nullptr && module->HasModuleDeclaration() &&
                                module->ModuleName() == path.fullName.Utf8() &&
                                (path.target == nullptr || path.target == module);
        bool const nested = DefinesNamespace(node, path.fullName.Utf8());
        if (nested && path.target != nullptr) {
            // CheckModuleNames diagnoses this even for hidden definitions.
            return nullptr;
        }
        if (!sameModule && !nested) {
            auto *site = path.request != nullptr ? path.request->Source() : path.origin;
            binder->ThrowError(site->Start(), diagnostic::IDENTIFIER_REDECLARED, {path.fullName});
            return nullptr;
        }
        base = existing->AsLocalVariable();
    } else if (path.target != nullptr) {
        base = NewModuleBinding(binder, scope, path, path.target);
    }
    if (path.children.empty()) {
        return base;
    }

    auto **children = binder->Allocator()->New<LocalVariable *[]>(path.children.size());
    size_t count = 0;
    for (auto const &[name, descendant] : path.children) {
        auto *child = ResolvePath(scope, descendant, PublicMember(base, name));
        if (child != nullptr) {
            children[count++] = child;
        }
    }
    return NewModuleBinding(binder, scope, path, nullptr, {children, count}, base);
}

template <typename VisitPath, typename VisitImport>
static void VisitModuleImports(Binder *binder, parser::Program *program, VisitPath path, VisitImport named)
{
    if (program->HasModuleDeclaration()) {
        path(program, program->Ast());
    }
    for (auto *stmt : program->Ast()->Statements()) {
        if (!stmt->IsImportDeclaration()) {
            continue;
        }
        auto *import = stmt->AsImportDeclaration();
        if (!import->IsModuleImport()) {
            named(import);
        } else if (auto *target = binder->GetExternalProgram(import)) {
            path(target, import);
        }
    }
}

EarlyTypeLookup::EarlyTypeLookup(Binder *binder, parser::Program *program)
{
    auto path = [this](const parser::Program *target, const ir::AstNode *) {
        if (target->HasModuleDeclaration()) {
            auto name = target->ModuleName();
            imports_.insert(name.substr(0, name.find('.')));
        }
    };
    auto named = [this](const ir::ImportDeclaration *import) {
        for (auto *specifier : import->Specifiers()) {
            if (auto *local = ir::ImportBinding(specifier)) {
                imports_.insert(local->Name().Utf8());
            }
        }
    };
    VisitModuleImports(binder, program, path, named);
}

lexer::TokenType EarlyTypeLookup::Builtin(const ir::TypeNode *type, const Scope *scope) const
{
    using TT = lexer::TokenType;
    if (scope == nullptr || type == nullptr || !type->IsTypeReference() || type->AsTypeReference()->IsQualified() ||
        type->AsTypeReference()->TypeArguments() != nullptr) {
        return TT::LITERAL_IDENT;
    }
    auto *id = type->AsTypeReference()->TargetName();
    if (id->LookupOrigin() != ir::Identifier::Lookup::PRELUDE) {
        // A compiled enum can be requested after the prelude is installed.
        if (auto *binding = scope->FindLexical(id).variable) {
            auto *decl = binding->Declaration();
            return decl->IsIntrinsicTypeDecl() ? decl->AsIntrinsicTypeDecl()->Builtin() : TT::LITERAL_IDENT;
        }
        if (imports_.count(id->Name().Utf8()) != 0) {
            return TT::LITERAL_IDENT;
        }
    }
    return lexer::ClassifyIdentifier(id->Name().Utf8()).keyword;
}

void Binder::ExportLookup::InstallImports(GlobalScope *scope, parser::Program *program)
{
    ModulePath::Forest paths;
    if (program != nullptr) {
        auto path = [&](parser::Program *target, ir::AstNode *origin) {
            if (!target->HasModuleDeclaration()) {
                binder->ThrowError(origin->AsImportDeclaration()->Source()->Start(),
                                   diagnostic::IMPORTED_MODULE_NAME_REQUIRED, {target->FileNameWithExtension()});
                return;
            }
            ModulePath::Add(paths, target, origin);
        };
        auto named = [this](ir::ImportDeclaration *import) { binder->BuildImportDeclaration(import, *this); };
        VisitModuleImports(binder, program, path, named);
        if (paths.empty()) {
            return;
        }
    }

    // The prelude owns its paths. Only rebuild a shared prefix when a
    // compilation unit also contributes a path under that root.
    for (auto *target : binder->GetContext()->parser->GetImportPathManager()->Prelude()) {
        auto name = target->ModuleName();
        if (!target->HasModuleDeclaration() || name == "arkruntime") {
            continue;
        }
        if (program == nullptr || paths.count(name.substr(0, name.find('.'))) != 0) {
            ModulePath::Add(paths, target, target->Ast());
        }
    }
    for (auto const &[name, path] : paths) {
        auto *existing = scope->FindExplicit(name, ResolveBindingOptions::ALL);
        if (existing == nullptr && program != nullptr) {
            existing = program->GlobalClassScope()->FindLocal(name, ResolveBindingOptions::ALL);
        }
        if (existing != nullptr && path.request == nullptr) {
            continue;  // A local name hides the implicit path.
        }
        if (auto *binding = ResolvePath(scope, path, existing)) {
            scope->InsertOrAssignBinding(name, binding);
        }
    }
}

// A successful lookup through an explicit export supplies its own
// spelling. A direct lookup can also return a private declaration so
// that both imports and re-exports diagnose the missing publication.
static bool CheckImportAccess(Binder *binder, const ir::ImportDeclaration *import, const ir::Identifier *name,
                              const ir::AstNode *declaration, bool explicitExport)
{
    if (explicitExport || ir::IsExported(declaration)) {
        return true;
    }
    if (ir::IsDefaultExported(declaration)) {
        if (name->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
            return true;
        }
        binder->ThrowError(import->Start(), diagnostic::DEFAULT_EXPORT_AS_NAMED_IMPORT);
    } else if (ir::HasExportAlias(declaration)) {
        binder->ThrowError(name->Start(), diagnostic::IMPORTED_NAME_NOT_FOUND, {name->Name()});
    } else {
        binder->ThrowError(import->Start(), diagnostic::IMPORT_OF_UNEXPORTED_NAME, {name->Name()});
    }
    return false;
}

bool Binder::DetectNameConflict(const util::StringView localName, Variable *const var, Variable *const otherVar,
                                ir::Identifier const *local)
{
    if (otherVar == nullptr || var == otherVar ||
        (ModuleTarget(var) != nullptr && ModuleTarget(var) == ModuleTarget(otherVar))) {
        return false;
    }

    if (var->Declaration()->IsFunctionDecl() && otherVar->Declaration()->IsFunctionDecl()) {
        ThrowError(local->Start(), diagnostic::OVERLOADS_IN_DIFFERENT_SCOPES);
        return true;
    }

    bool isAmbient = var->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::DECLARE) && !otherVar->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::DECLARE);
    if (isAmbient) {
        return false;
    }

    ThrowRedeclarationError(local->Start(), var, otherVar, localName);
    return true;
}

void Binder::BindNamedImport(ir::ImportSpecifier *importSpecifier, const ir::ImportDeclaration *import, Variable *var,
                             bool explicitExport)
{
    auto imported = importSpecifier->Imported()->Name();
    if (var == nullptr) {
        ThrowError(importSpecifier->Start(), diagnostic::IMPORTED_NAME_NOT_FOUND, {imported});
        return;
    }

    auto *local = importSpecifier->Local();
    auto *node = var->Declaration()->Node();
    if (!CheckImportAccess(this, import, importSpecifier->Imported(), node, explicitExport)) {
        return;
    }

    if (var->Declaration()->Node()->IsAnnotationDeclaration() &&
        var->Declaration()->Node()->AsAnnotationDeclaration()->GetBaseName()->Name() != local->Name()) {
        ThrowError(import->Start(), diagnostic::RENAMED_ANNOTATION, {var->Declaration()->Name()});
        return;
    }

    importSpecifier->Imported()->SetVariable(var);
    InstallImport(local, var);
}

void Binder::InstallImport(ir::Identifier *local, Variable *var)
{
    local->SetVariable(var);
    const auto &localName = local->Name();
    auto *global = Program()->GlobalClassScope()->FindLocal(localName, ResolveBindingOptions::ALL);
    auto *previous = TopScope()->Scope::FindLocal(localName, ResolveBindingOptions::ALL);
    if (DetectNameConflict(localName, var, global, local) || DetectNameConflict(localName, var, previous, local)) {
        return;
    }
    // Ambient annotations are compared with the local definition via its
    // name binding. Other declarations must keep the implementation local.
    if (var->Declaration()->IsAnnotationDecl()) {
        TopScope()->InsertOrAssignForeignBinding(localName, var);
    } else {
        TopScope()->InsertForeignBinding(localName, var);
    }
}

void Binder::BindDefaultImport(parser::Program *importedProgram, ir::ImportDefaultSpecifier *importDefaultSpecifier,
                               const ir::ImportDeclaration *import, ExportLookup &lookup)
{
    auto *local = importDefaultSpecifier->Local();
    auto *var = lookup.Find(importedProgram, compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY).first;
    if (var != nullptr) {
        InstallImport(local, var);
        return;
    }
    ThrowError(import->Start(), diagnostic::MISSING_DEFAULT_EXPORT);
}

parser::Program *Binder::GetExternalProgram(const ir::ImportDeclaration *import)
{
    return ResolveProvider(import->Target(), import->Start());
}

parser::Program *Binder::ResolveProvider(parser::Program *target, const lexer::SourcePosition &position)
{
    if (target == nullptr || !target->IsDeclarationModule()) {
        return target;
    }
    // A later source import can supply the implementation of this contract.
    const auto &info = target->GetImportInfo();
    auto *program = GetContext()->parser->GetImportPathManager()->SearchResolved(info);
    if (program == nullptr) {
        ThrowError(position, diagnostic::IMPORTED_MODULE_NOT_FOUND, {info.ResolvedSource()});
    }
    return program;
}

// Bind the failed name once so its uses don't fall through to a prelude
// homonym or each report a second error.
static Variable *ImportError(Binder *binder, util::StringView name, ir::AstNode *origin)
{
    auto *scope = binder->TopScope();
    auto *decl = binder->Allocator()->New<ImportDecl>(name, origin);
    auto *var = binder->Allocator()->New<LocalVariable>(decl, VariableFlags::READONLY | VariableFlags::INITIALIZED);
    var->SetScope(scope);
    var->SetTsType(binder->GetContext()->GetChecker()->GlobalTypeError());
    scope->InsertBinding(name, var);
    return var;
}

static void ReportMissingModule(Binder *binder, const ir::AstNode *source)
{
    auto module = source->IsModuleName() ? source->AsModuleName()->Name() : source->AsStringLiteral()->Str();
    binder->ThrowError(source->Start(), diagnostic::IMPORTED_MODULE_NOT_FOUND, {module});
}

static Variable *RecoverImport(Binder *binder, ir::AstNode *spec)
{
    auto *scope = binder->TopScope();
    auto *local = ir::ImportBinding(spec);
    if (local == nullptr || local->Variable() != nullptr) {
        return nullptr;
    }
    if (auto *existing = scope->Scope::FindLocal(local->Name(), ResolveBindingOptions::ALL)) {
        return existing;
    }
    auto *var = ImportError(binder, local->Name(), spec);
    local->SetVariable(var);
    local->SetTsType(var->TsType());
    return var;
}

static void TraverseAST(Binder *binder)
{
    for (auto *stmt : binder->Program()->Ast()->Statements()) {
        if (!stmt->IsImportDeclaration()) {
            binder->ResolveReference(stmt);
        } else if (binder->GetContext()->diagnosticEngine->IsAnyError() &&
                   !binder->CanDeferMembers(binder->TopScope())) {
            for (auto *spec : stmt->AsImportDeclaration()->Specifiers()) {
                RecoverImport(binder, spec);
            }
        }
    }
}

// A module and a type in another module can claim the same descriptor.
// Check all bound names before the emitter merges external dependencies.
static void CheckModuleNames(Binder *binder)
{
    std::set<std::string_view> modules {binder->Program()->ModuleName()};
    // A project build emits every implementation, one compiler invocation
    // per output. A single input uses the same index only to find providers.
    auto *project = binder->GetContext()->project;
    auto *externalDecls = binder->Program()->GetExternalDecls();
    externalDecls->Visit([&modules](auto *program) { modules.insert(program->ModuleName()); });
    const auto hasChild = [&](const std::string &prefix) {
        auto next = modules.lower_bound(prefix);
        return (next != modules.end() && next->substr(0, prefix.size()) == prefix) ||
               (project != nullptr && project->HasImplementationWithPrefix(prefix));
    };
    // Even an unreferenced private record can clash with a separately built
    // module. Only open namespaces that are prefixes of actual module names.
    auto openPrefix = [&](auto &self, ir::ClassDefinition *ns) -> void {
        if (ns->Scope() != nullptr || !ns->IsNamespaceTransformed()) {
            return;
        }
        auto prefix = ns->InternalName().Mutf8() + ".";
        if (!hasChild(prefix)) {
            return;
        }
        binder->BindNamespace(ns);
        for (auto *member : ns->Body()) {
            if (member->IsClassDeclaration()) {
                self(self, member->AsClassDeclaration()->Definition());
            }
        }
    };
    const auto check = [&](util::StringView name, const ir::Identifier *id) {
        if (modules.count(name.Utf8()) != 0 || (project != nullptr && project->HasImplementation(name.Utf8()))) {
            binder->ThrowError(id->Start(), diagnostic::IDENTIFIER_REDECLARED, {name});
        }
    };
    const auto checkTable = [&](const RecordTable &table) {
        for (auto *cls : table.ClassDefinitions()) {
            openPrefix(openPrefix, cls);
        }
        for (auto *cls : table.ClassDefinitions()) {
            if (!cls->IsGlobal()) {
                check(cls->InternalName(), cls->Ident());
            }
        }
        for (auto *iface : table.InterfaceDeclarations()) {
            check(iface->InternalName(), iface->Id());
        }
        for (auto *annotation : table.AnnotationDeclarations()) {
            check(annotation->InternalName(), annotation->GetBaseName());
        }
    };
    checkTable(binder->Program()->Records());
    externalDecls->Visit([&](auto *program) {
        checkTable(program->Records());
        auto *index = program->Declarations();
        if (index == nullptr) {
            return;
        }
        std::string prefix(program->ModuleName());
        prefix += '.';
        if (!hasChild(prefix)) {
            return;
        }
        for (auto [key, range] : index->pending) {
            if (!range.record) {
                continue;
            }
            auto name = prefix;
            name += key;
            if (modules.count(name) != 0 || (project != nullptr && project->HasImplementation(name))) {
                binder->ThrowError(lexer::SourcePosition::AtOffset(range.start, program),
                                   diagnostic::IDENTIFIER_REDECLARED, {util::StringView(name)});
            }
        }
    });
}

GlobalScope *Binder::BuildPrelude()
{
    auto *scope = Allocator()->New<GlobalScope>(Allocator());
    for (auto *program : GetContext()->parser->GetImportPathManager()->Prelude()) {
        if (program->ModuleName() != "arkruntime" && program->Declarations() != nullptr) {
            auto *globals = GetContext()->GetChecker()->GetGlobalTypesHolder();
            ExportLookup lookup(this);
            lookup.VisitNames(program, [&](auto name, auto *, size_t) {
                std::string full(program->ModuleName());
                full += '.';
                full += name.Utf8();
                constexpr auto &records = compiler::Signatures::STDLIB_RECORDS;
                if (!globals->NameToId(util::StringView(full)) &&
                    std::find(records.begin(), records.end(), full) == records.end()) {
                    scope->AddPreludeName(name, program);
                } else if (auto *variable = lookup.FindPublic(program, name)) {
                    scope->InsertForeignBinding(name, variable);
                }
            });
            continue;
        }
        if (program->ModuleName() != "arkruntime") {
            for (auto [name, variable] : GetNamedExports(program)) {
                scope->InsertForeignBinding(name, variable);
            }
            continue;
        }
        // Only generated code can name these runtime bindings.
        auto add = [&](util::StringView name) {
            auto *variable = ExportLookup(this).Find(program, name).first;
            if (variable == nullptr) {
                ThrowError(program->Ast()->Start(), diagnostic::IMPORTED_NAME_NOT_FOUND, {name});
                return;
            }
            scope->InsertForeignBinding(compiler::ArkruntimeImportName(name, Allocator()), variable);
        };
        add("stub");
        add("annotation");
        for (auto name : compiler::Signatures::ARKRUNTIME_CLASS_IMPORTS) {
            add(util::StringView(name));
        }
    }
    ExportLookup(this).InstallImports(scope, nullptr);

    auto install = [&](IntrinsicTypeDecl *decl) {
        auto *var = Allocator()->New<GlobalVariable>(decl, VariableFlags::TYPE);
        var->SetScope(scope);
        scope->InsertBinding(decl->Name(), var);
    };
    for (auto kind : lexer::BUILTIN_TYPES) {
        install(Allocator()->New<IntrinsicTypeDecl>(util::StringView(lexer::TokenToString(kind)), kind));
    }
    using Names = compiler::Signatures;
    for (auto name : {Names::ANY_TYPE_NAME, Names::FIXED_ARRAY_TYPE_NAME, Names::VALUE_ARRAY_TYPE_NAME,
                      Names::AWAITED_TYPE_NAME, Names::RETURN_TYPE_TYPE_NAME, Names::NON_NULLABLE_TYPE_NAME}) {
        install(Allocator()->New<IntrinsicTypeDecl>(util::StringView(name)));
    }
    return scope;
}

void Binder::BindImports(GlobalScope *prelude)
{
    ExportLookup lookup(this);
    const auto bind = [this, prelude, &lookup](parser::Program *program) {
        if (program->IsASTLowered()) {
            return;
        }
        GlobalScopeContext scope(this, program);
        TopScope()->SetPrelude(prelude);
        // Namespace bindings already exist so that a cyclic re-export can
        // refer to them. The module's own declarations are now complete.
        for (auto const &[name, binding] : TopScope()->Bindings()) {
            if (!binding->Declaration()->IsModuleNamespaceDecl()) {
                continue;
            }
            if (auto *local = program->GlobalClassScope()->FindLocal(name, ResolveBindingOptions::ALL)) {
                ThrowError(local->Declaration()->Node()->Start(), diagnostic::IDENTIFIER_REDECLARED, {name});
            }
        }
        lookup.InstallImports(TopScope(), program);
    };
    // A source import can load an alias immediately. Its right hand side
    // needs the provider's prelude and deferred imports, even when the
    // source was queued before the provider in a simultaneous build.
    auto *externals = Program()->GetExternalDecls();
    for (auto *program : externals->Get<util::ModuleKind::CACHE_DECL>()) {
        if (program->Declarations() != nullptr) {
            bind(program);
        }
    }
    externals->Visit([&bind](auto *program) {
        if (program->Declarations() == nullptr) {
            bind(program);
        }
    });
    bind(Program());
}

void Binder::BuildProgram()
{
    // Make every module's imports visible before resolving any signatures.
    BindImports(BuildPrelude());
    auto *externals = Program()->GetExternalDecls();
    externals->Visit([this](auto *program) { BuildExternalProgram(program); });
    TraverseAST(this);
    CheckModuleNames(this);
    ValidateExports();
}

static void LoadRuntimeAnnotations(parser::Program *program)
{
    auto *binding = FindModuleBinding(program, "annotation");
    if (binding == nullptr || !binding->Declaration()->Node()->IsClassDefinition()) {
        return;
    }
    // The emitter references these records even when the source has no annotations.
    auto *owner = binding->Declaration()->Node()->AsClassDefinition();
    if (!owner->IsNamespaceTransformed()) {
        return;
    }
    program->Binder()->BindNamespace(owner);
    auto *scope = owner->Scope()->AsClassScope();
    if (program->Binder()->GetContext()->options->IsEmitDeclaration()) {
        compiler::ScopesInitPhase::LoadDeclaration(scope, "ModuleDeclaration");
    }
    for (std::string_view record : {compiler::Signatures::ARKRUNTIME_ANNOTATION_MODULE,
                                    compiler::Signatures::ARKRUNTIME_ANNOTATION_FUNCTIONAL_REFERENCE,
                                    compiler::Signatures::ARKRUNTIME_ANNOTATION_ASYNC}) {
        compiler::ScopesInitPhase::LoadDeclaration(scope, util::StringView(record.substr(record.rfind('.') + 1U)));
    }
}

void Binder::BuildExternalProgram(parser::Program *extProgram)
{
    GlobalScopeContext global(this, extProgram);
    if (!extProgram->IsASTLowered()) {
        TraverseAST(this);
        if (extProgram->ModuleName() == "arkruntime" && extProgram->Declarations() != nullptr) {
            LoadRuntimeAnnotations(extProgram);
        }
    }
    if (!CanDeferMembers(TopScope())) {
        ValidateExports();
    }
}

void GlobalScope::DeferImport(util::StringView name, ir::AstNode *specifier)
{
    ES2PANDA_ASSERT(!IsForeignBinding(name));
    foreignBindings_.emplace(name, specifier);
}

Variable *Binder::BindIndexedImport(util::StringView local, util::StringView imported, uint32_t clause)
{
    const auto request = Program()->Declarations()->requests[clause - 1U];
    auto *source = request.source;
    auto *target = ResolveProvider(request.target, source->Start());
    if (target == nullptr) {
        ReportMissingModule(this, source);
    } else {
        bool isDefault = imported == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY;
        ExportLookup lookup(this);
        auto *var = isDefault ? lookup.Find(target, imported).first : lookup.FindPublic(target, imported);
        if (var != nullptr) {
            TopScope()->InsertForeignBinding(local, var);
            return var;
        }
        if (isDefault) {
            ThrowError(source->Start(), diagnostic::MISSING_DEFAULT_EXPORT);
        } else {
            ThrowError(source->Start(), diagnostic::IMPORTED_NAME_NOT_FOUND, {imported});
        }
    }
    return ImportError(this, local, source);
}

Variable *GlobalScope::FindExplicit(util::StringView name, ResolveBindingOptions options) const
{
    auto *local = Scope::FindLocal(name, options);
    if (local != nullptr) {
        return local;
    }
    if (!providers_.empty()) {
        if (auto it = providers_.find(name); it != providers_.end()) {
            return it->second->Binder()->FindNamedExport(it->second, name);
        }
    }
    auto *program = Node() != nullptr ? DeclaringProgram() : nullptr;
    if (program != nullptr && program->Declarations() != nullptr && program->GlobalClass() != nullptr &&
        program->GlobalClass()->Scope() != nullptr) {
        compiler::ScopesInitPhase::LoadDeclaration(program->GlobalClassScope(), name);
        if (auto *binding = Scope::FindLocal(name, options)) {
            return binding;
        }
        if (auto *entry = program->GetImportInfo().Interface()->FindImport(name.Utf8())) {
            auto *binder = program->Binder();
            GlobalScopeContext global(binder, program);
            // The caller's key can be temporary. Cache the spelling owned by the interface.
            return binder->BindIndexedImport(entry->name()->string_view(), ImportedName(entry), entry->clause());
        }
    }
    auto it = foreignBindings_.find(name);
    if (it == foreignBindings_.end() || it->second == nullptr) {
        return nullptr;
    }
    // Consume the request even if binding fails. Error recovery can look up
    // the same name again and must not repeat the import diagnostic.
    auto *specifier = std::exchange(it->second, nullptr);
    auto *owner = DeclaringProgram();
    auto *binder = owner->Binder();
    GlobalScopeContext global(binder, owner);
    Binder::ExportLookup lookup(binder);
    auto *import = specifier->Parent()->AsImportDeclaration();
    auto *target = binder->GetExternalProgram(import);
    if (target != nullptr) {
        binder->BindImportSpecifier(target, specifier, lookup);
    } else {
        ReportMissingModule(binder, import->Source());
    }
    auto *binding = Scope::FindLocal(name, options);
    return binding == nullptr ? RecoverImport(binder, specifier) : binding;
}

void Binder::BindImportSpecifier(parser::Program *target, ir::AstNode *specifier, ExportLookup &lookup)
{
    auto *decl = specifier->Parent()->AsImportDeclaration();
    if (specifier->IsImportSpecifier()) {
        auto *named = specifier->AsImportSpecifier();
        auto [variable, explicitExport] = lookup.Find(target, named->Imported()->Name());
        BindNamedImport(named, decl, variable, explicitExport);
    } else {
        BindDefaultImport(target, specifier->AsImportDefaultSpecifier(), decl, lookup);
    }
}

void Binder::BuildImportDeclaration(ir::ImportDeclaration *decl, ExportLookup &lookup)
{
    if (!decl->IsValid() && Program()->Declarations() != nullptr) {
        // Keep unavailable imports in the lexical scope. Otherwise a prelude
        // homonym can silently supply a different type in a public signature.
        for (auto *specifier : decl->Specifiers()) {
            if (auto *local = ir::ImportBinding(specifier)) {
                TopScope()->DeferImport(local->Name(), specifier);
            }
        }
        return;
    }
    if (!decl->IsValid() || decl->Specifiers().empty()) {
        return;
    }

    auto *program = GetExternalProgram(decl);
    if (program == nullptr || program->Ast() == nullptr || program->Ast()->Scope() == nullptr) {
        return;
    }
    const bool checked = CanDeferMembers(TopScope());
    for (auto *specifier : decl->Specifiers()) {
        if (!specifier->IsImportSpecifier() && !specifier->IsImportDefaultSpecifier()) {
            continue;
        }
        if (checked) {
            auto local = ir::ImportBinding(specifier)->Name();
            // The producer checked aliases and accessibility. Resolve a
            // published signature's imports only when that signature is bound.
            if (TopScope()->FindExplicit(local, ResolveBindingOptions::ALL) == nullptr &&
                !TopScope()->IsForeignBinding(local) &&
                Program()->GlobalClassScope()->FindLocal(local, ResolveBindingOptions::ALL) == nullptr) {
                TopScope()->DeferImport(local, specifier);
                continue;
            }
        }
        BindImportSpecifier(program, specifier, lookup);
    }
}

Variable *Binder::FindNamedExport(parser::Program *program, util::StringView name)
{
    return ExportLookup(this).FindPublic(program, name);
}

// Follow wildcard edges in source order, breadth first, just as Find does.
// The first direct declaration of a name gives its shortest route. An alias
// can forward again or rename the request, so it still needs ordinary lookup.
template <class Visit>
void Binder::ExportLookup::VisitNames(parser::Program *target, Visit visit)
{
    std::vector<std::pair<parser::Program *, size_t>> pending {{target, 0}};
    std::unordered_set<parser::Program *> visited;
    for (size_t i = 0; i < pending.size(); ++i) {
        auto *program = pending[i].first;
        size_t first = pending[i].second;
        if (program == nullptr || !visited.insert(program).second) {
            continue;
        }
        if (program->Is<util::ModuleKind::METADATA_DECL>()) {
            ForEachExportedType(program, [&](auto name, auto *) { visit(name, program, first); });
            auto *global = program->GlobalClassScope();
            for (auto *scope : {global->StaticFieldScope(), global->StaticMethodScope()}) {
                for (auto const &[name, variable] : scope->Bindings()) {
                    if (ir::IsExported(variable->Declaration()->Node())) {
                        visit(name, program, first);
                    }
                }
            }
        } else {
            for (auto name : program->Exports().named.direct) {
                visit(name, program, first);
            }
            auto *module = program->GetImportInfo().Interface();
            if (program->Declarations() != nullptr && module->entry->forwarded() != nullptr) {
                for (auto *entry : *module->entry->forwarded()) {
                    util::StringView name(entry->name()->string_view());
                    if (entry->clause() != 0 && name != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
                        visit(name, program, first);
                    }
                }
            }
        }
        for (auto const &[name, alias] : program->Exports().aliases) {
            if (name != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
                visit(name, program, first);
            }
        }
        if (!program->Exports().wildcards.empty()) {
            const auto &targets = GetWildcards(program).targets;
            for (size_t edge = 0; edge < targets.size(); ++edge) {
                pending.emplace_back(targets[edge], program == target ? edge : first);
            }
        }
    }
}

std::map<util::StringView, Variable *> Binder::GetNamedExports(parser::Program *target)
{
    ExportLookup lookup(this);
    ExportBindings names;
    lookup.VisitNames(target, [&](auto name, auto *provider, size_t) {
        auto [it, inserted] = names.try_emplace(name, nullptr);
        if (!inserted) {
            return;
        }
        auto *start = provider->Exports().aliases.count(name) == 0 ? provider : target;
        it->second = lookup.FindPublic(start, name);
    });
    for (auto it = names.begin(); it != names.end();) {
        it = it->second != nullptr ? std::next(it) : names.erase(it);
    }
    return names;
}

// Every published edge must shorten the distance to the declaration.
// In particular, two sides of a cycle must not forward a name to each other.
std::vector<std::vector<util::StringView>> Binder::WildcardExports(parser::Program *program)
{
    const auto &exports = program->Exports();
    ExportLookup lookup(this);
    std::unordered_set<util::StringView> names;
    std::vector<std::vector<util::StringView>> result(exports.wildcards.size());
    lookup.VisitNames(program, [&](auto name, auto *provider, size_t edge) {
        if (!names.insert(name).second || provider == program) {
            return;
        }
        if (provider->Exports().aliases.count(name) == 0 || lookup.Find(program, name, &edge).first != nullptr) {
            result[edge].push_back(name);
        }
    });
    for (auto &group : result) {
        std::sort(group.begin(), group.end());
    }
    return result;
}

static bool SameExport(const Variable *left, const Variable *right)
{
    if (left == right) {
        return true;
    }
    return ModuleTarget(left) != nullptr && ModuleTarget(left) == ModuleTarget(right);
}

static util::StringView ExportSpelling(util::StringView name)
{
    return name == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY ? util::StringView("default") : name;
}

static void RecordExport(Binder *binder, ExportBindings &exported, const ir::Identifier *name, Variable *variable)
{
    if (variable == nullptr || (variable->TsType() != nullptr && variable->TsType()->IsTypeError())) {
        return;
    }
    if (variable->Declaration()->IsAnnotationDecl() && variable->Declaration()->Name() != name->Name()) {
        binder->ThrowError(name->Start(), diagnostic::RENAMED_ANNOTATION, {variable->Declaration()->Name()});
        return;
    }
    auto [it, inserted] = exported.emplace(name->Name(), variable);
    if (inserted) {
        return;
    }
    auto spelling = ExportSpelling(name->Name());
    if (!SameExport(it->second, variable)) {
        binder->ThrowError(name->Start(), diagnostic::AMBIGUOUS_EXPORT, {spelling});
    } else {
        binder->GetContext()->diagnosticEngine->LogDiagnostic(diagnostic::DUPLICATE_EXPORT,
                                                              util::DiagnosticMessageParams {spelling}, name->Start());
    }
}

static void CheckTypeExport(Binder *binder, const ir::Statement *clause, const ir::AstNode *spec,
                            const ir::Identifier *source)
{
    if (!clause->HasAnyModifier(ir::ModifierFlags::TYPE_ONLY) && !spec->HasAnyModifier(ir::ModifierFlags::TYPE_ONLY)) {
        return;
    }
    auto *target = source->Variable();
    if (!target->IsTypeDeclaration() && !checker::IsTypeError(target->TsType())) {
        binder->ThrowError(source->Start(), diagnostic::TYPE_EXPORT_OF_NON_TYPE, {ExportSpelling(source->Name())});
    }
}

static void ValidateLocalExports(Binder *binder, ExportBindings &exported, const ir::ExportNamedDeclaration *clause,
                                 const ClassScope *ns = nullptr)
{
    for (auto *spec : clause->Specifiers()) {
        auto *source = spec->Local();
        auto *name = spec->Exported();
        if (source->IsErrorPlaceHolder() || name->IsErrorPlaceHolder()) {
            continue;
        }
        auto *var = ns == nullptr ? FindModuleBinding(binder->Program(), source->Name(), clause)
                                  : ns->FindLocal(source->Name(), ResolveBindingOptions::ALL);
        if (var == nullptr && ns == nullptr && binder->TopScope()->IsForeignBinding(source->Name())) {
            // A local export list is a use of its imported name. Lookups
            // through a cycle follow the original specifier in Find instead.
            var = binder->TopScope()->FindExplicit(source->Name(), ResolveBindingOptions::ALL);
        }
        if (var == nullptr) {
            binder->ThrowError(source->Start(), diagnostic::MISSING_EXPORT_BINDING, {ExportSpelling(source->Name())});
            continue;
        }
        source->SetVariable(var);
        CheckTypeExport(binder, clause, spec, source);
        if (!spec->IsDefaultExport() && !ir::IsDefaultExported(clause)) {
            RecordExport(binder, exported, name, var);
        }
    }
}

void Binder::ExportLookup::ValidateForwarded(ExportBindings &exported, const ir::ReExportDeclaration *clause)
{
    auto *edge = clause->Import();
    auto *target = binder->GetExternalProgram(edge);
    for (auto *spec : edge->Specifiers()) {
        if (spec->IsImportNamespaceSpecifier()) {
            if (auto *name = spec->AsImportNamespaceSpecifier()->Local()) {
                RecordExport(binder, exported, name, name->Variable());
            }
            continue;
        }
        if (!spec->IsImportSpecifier()) {
            continue;
        }
        auto *imported = spec->AsImportSpecifier()->Imported();
        auto *name = spec->AsImportSpecifier()->Local();
        auto [var, alias] = Find(target, imported->Name());
        if (var == nullptr) {
            binder->ThrowError(imported->Start(), diagnostic::MISSING_REEXPORT_TARGET,
                               {ExportSpelling(imported->Name())});
            continue;
        }
        auto *node = var->Declaration()->Node();
        if (!CheckImportAccess(binder, edge, imported, node, alias)) {
            continue;
        }
        imported->SetVariable(var);
        name->SetVariable(var);
        CheckTypeExport(binder, clause, spec, imported);
        RecordExport(binder, exported, name, var);
    }
}

void Binder::ExportLookup::Validate(const parser::ModuleExports::Named &named, const ClassScope *ns)
{
    if (named.clauses.empty()) {
        return;
    }
    ExportBindings exported;
    for (auto name : named.direct) {
        if (ns == nullptr && binder->Program()->Exports().aliases.count(name) == 0) {
            continue;
        }
        auto *own = ns == nullptr ? FindModuleBinding(binder->Program(), name)
                                  : ns->FindLocal(name, ResolveBindingOptions::ALL);
        if (own != nullptr) {
            exported.emplace(name, own);
        }
    }
    for (auto *clause : named.clauses) {
        if (clause->IsExportNamedDeclaration()) {
            ValidateLocalExports(binder, exported, clause->AsExportNamedDeclaration(), ns);
        } else {
            ValidateForwarded(exported, clause->AsReExportDeclaration());
        }
    }
}

void Binder::ValidateExports()
{
    auto const &exports = Program()->Exports();
    ExportLookup lookup(this);
    for (auto const &[owner, named] : exports.namespaceExports) {
        if (owner->Scope() != nullptr) {
            lookup.Validate(named, owner->Scope()->AsClassScope());
        }
    }
    lookup.Validate(exports.named);

    auto const &wildcards = exports.wildcards;
    // Explicit exports take precedence regardless of source order. Only
    // competing wildcards can make a remaining name ambiguous.
    if (wildcards.size() < 2) {
        return;
    }
    std::unordered_map<util::StringView, parser::Program *> first;
    for (auto *edge : wildcards) {
        auto *source = GetExternalProgram(edge);
        std::set<util::StringView> collisions;
        lookup.VisitNames(source, [&](auto name, auto *, size_t) {
            auto [it, inserted] = first.try_emplace(name, source);
            if (!inserted && it->second != source && exports.aliases.count(name) == 0) {
                collisions.insert(name);
            }
        });
        for (auto name : collisions) {
            auto *local = FindModuleBinding(Program(), name);
            if (local != nullptr && ir::IsExported(local->Declaration()->Node())) {
                continue;
            }
            auto *&previous = first.at(name);
            auto *left = lookup.FindPublic(previous, name);
            auto *right = lookup.FindPublic(source, name);
            if (left == nullptr) {
                previous = source;
            } else if (right != nullptr && !SameExport(left, right)) {
                ThrowError(edge->Start(), diagnostic::AMBIGUOUS_WILDCARD_REEXPORT, {name});
            }
        }
    }
}

}  // namespace ark::es2panda::varbinder
