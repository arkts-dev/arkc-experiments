/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

#include "compiler/lowering/ets/topLevelStmts/importExportDecls.h"
#include "generated/diagnostic.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "generated/signatures.h"
#include "ir/astNodeHelpers.h"
#include "ir/ets/destructuring.h"
#include "ir/ets/module.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/module/importDeclaration.h"
#include "ir/expressions/identifier.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/statement.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "parser/parser.h"

#include <algorithm>

namespace ark::es2panda::compiler {

// All parts of a namespace must be joined before visiting its nested scopes.
static void MergeNamespaces(ir::Module *module, public_lib::Context *ctx)
{
    ArenaUnorderedMap<util::StringView, ir::Module *> namespaces {ctx->allocator->Adapter()};
    auto merge = [&](ir::Statement *statement) {
        if (!statement->IsModule()) {
            return false;
        }
        auto *ns = statement->AsModule();
        const auto name = ns->Ident()->Name();
        auto [it, inserted] = namespaces.emplace(name, ns);
        if (inserted) {
            return false;
        }
        auto *first = it->second;
        if (first->Modifiers() != ns->Modifiers()) {
            ctx->parser->LogError(diagnostic::NAMESPACE_MODIFIER_MISMATCH, {name.Mutf8()}, ns->Start());
        }
        if (first->HasAnnotations() && ns->HasAnnotations()) {
            ctx->parser->LogError(diagnostic::NAMESPACE_ANNOTATION_CONFLICT, {name.Mutf8()}, ns->Start());
        } else if (ns->HasAnnotations()) {
            first->SetAnnotations(std::move(ns->AnnotationsForUpdate()));
        }
        // A source range can span fragments of the same file only.
        if (first->Start().Program() == ns->End().Program()) {
            first->SetEnd(ns->End());
        }
        auto &statements = ns->StatementsForUpdates();
        if (first->Statements().empty()) {
            first->SetStatements(std::move(statements));
        } else {
            for (auto *member : statements) {
                first->AddStatement(member);
            }
            statements.clear();
        }
        ns->SetParent(nullptr);
        return true;
    };
    auto &body = module->StatementsForUpdates();
    body.erase(std::remove_if(body.begin(), body.end(), merge), body.end());
}

void ImportExportDecls::AddAlias(util::StringView name, const ir::Identifier *local, const ir::AstNode *declaration)
{
    // A name can have several spellings for the same binding. Index its first
    // occurrence for lookup. The binder validates all claims after imports bind.
    exports_.aliases.try_emplace(name, parser::ModuleExports::Alias {local->Name(), declaration});
}

static bool ExportsDefault(const ir::Statement *statement)
{
    if (ir::IsDefaultExported(statement)) {
        return true;
    }
    if (statement->IsExportNamedDeclaration()) {
        auto const &specs = statement->AsExportNamedDeclaration()->Specifiers();
        return std::any_of(specs.begin(), specs.end(), [](auto *spec) { return spec->IsDefaultExport(); });
    }
    if (statement->IsReExportDeclaration()) {
        auto const &specs = statement->AsReExportDeclaration()->Import()->Specifiers();
        return std::any_of(specs.begin(), specs.end(), [](auto *spec) {
            return spec->IsImportSpecifier() &&
                   spec->AsImportSpecifier()->Local()->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY;
        });
    }
    return false;
}

void ImportExportDecls::ProcessScope(ir::Module *module)
{
    MergeNamespaces(module, ctx_);
    bool hasDefault = false;
    auto &statements = module->StatementsForUpdates();
    for (size_t i = 0; i < statements.size(); ++i) {
        auto *stmt = statements[i];
        if (ExportsDefault(stmt)) {
            if (hasDefault) {
                parser_->DiagnosticEngine().LogDiagnostic(diagnostic::MULTIPLE_DEFAULT_EXPORTS,
                                                          util::DiagnosticMessageParams {}, stmt->Start());
            }
            hasDefault = true;
        }
        if (stmt->IsExportNamedDeclaration()) {
            if (auto *decl = CollectLocalExports(stmt->AsExportNamedDeclaration()); decl != nullptr) {
                decl->SetParent(module);
                statements.insert(statements.begin() + i, decl);
                ++i;  // Keep the new initializer at the export's position.
            }
            continue;
        }
        stmt->Accept(this);
        if (stmt->IsReExportDeclaration()) {
            auto *import = stmt->AsReExportDeclaration()->Import();
            if (!import->IsValid()) {
                continue;
            }
            exports_.named.clauses.push_back(stmt);
            for (auto *spec : import->Specifiers()) {
                if (spec->IsImportSpecifier()) {
                    auto *item = spec->AsImportSpecifier();
                    AddAlias(item->Local()->Name(), item->Imported(), import);
                } else if (spec->IsImportNamespaceSpecifier()) {
                    auto *local = spec->AsImportNamespaceSpecifier()->Local();
                    if (local != nullptr) {
                        AddAlias(local->Name(), local, spec);
                    } else {
                        exports_.wildcards.push_back(import);
                    }
                }
            }
        }
    }
    MarkExports();
    if (hasDefault) {
        for (auto const &[name, node] : fieldMap_) {
            if (ir::IsDefaultExported(node) ||
                (node->IsVariableDeclarator() && ir::IsDefaultExported(node->Parent()))) {
                exports_.defaultName = name;
                break;
            }
        }
    }
}

void ImportExportDecls::HandleGlobalStmts(parser::Program *program)
{
    ProcessScope(program->Ast()->AsModule());
    if (auto *declarations = program->Declarations()) {
        auto &names = exports_.named.direct;
        for (auto [name, range] : declarations->pending) {
            if (name.find('.') != std::string_view::npos) {
                continue;
            }
            if (range.defaultExport) {
                exports_.defaultName = util::StringView(name);
            } else if (range.exported) {
                names.emplace_back(name);
            }
        }
        std::sort(names.begin(), names.end());
        names.erase(std::unique(names.begin(), names.end()), names.end());
    }
    program->SetExports(std::move(exports_));
}

void ImportExportDecls::HandleNamespace(parser::Program *program, ir::Module *ns, ir::ClassDefinition *owner)
{
    ProcessScope(ns);
    program->RecordNamespaceExports(owner, std::move(exports_.named));
}

void ImportExportDecls::VisitFunctionDeclaration(ir::FunctionDeclaration *funcDecl)
{
    fieldMap_.emplace(funcDecl->Function()->Id()->Name(), funcDecl->Function());
}

void ImportExportDecls::VisitVariableDeclaration(ir::VariableDeclaration *varDecl)
{
    for (auto *decl : varDecl->Declarators()) {
        if (ir::IsDefaultExported(varDecl) && decl != varDecl->Declarators().front()) {
            parser_->DiagnosticEngine().LogDiagnostic(diagnostic::MULTIPLE_DEFAULT_EXPORTS,
                                                      util::DiagnosticMessageParams {}, decl->Start());
        }
        auto *id = decl->Id();
        if (id->IsIdentifier()) {
            fieldMap_.emplace(id->AsIdentifier()->Name(), decl);
        } else if (id->IsDestructuring()) {
            for (auto *element : id->AsDestructuring()->Elements()) {
                if (element->IsIdentifier()) {
                    fieldMap_.emplace(element->AsIdentifier()->Name(), element);
                }
            }
        }
    }
}

void ImportExportDecls::VisitClassDeclaration(ir::ClassDeclaration *classDecl)
{
    fieldMap_.emplace(classDecl->Definition()->Ident()->Name(), classDecl);
}

void ImportExportDecls::VisitTSEnumDeclaration(ir::TSEnumDeclaration *enumDecl)
{
    fieldMap_.emplace(enumDecl->Key()->Name(), enumDecl);
}

void ImportExportDecls::VisitTSTypeAliasDeclaration(ir::TSTypeAliasDeclaration *typeAliasDecl)
{
    fieldMap_.emplace(typeAliasDecl->Id()->Name(), typeAliasDecl);
}

void ImportExportDecls::VisitTSInterfaceDeclaration(ir::TSInterfaceDeclaration *interfaceDecl)
{
    fieldMap_.emplace(interfaceDecl->Id()->Name(), interfaceDecl);
}

void ImportExportDecls::VisitAnnotationDeclaration(ir::AnnotationDeclaration *annotationDecl)
{
    fieldMap_.emplace(annotationDecl->GetBaseName()->Name(), annotationDecl);
}

void ImportExportDecls::VisitModule(ir::Module *etsModule)
{
    if (etsModule->IsScript()) {
        return;
    }
    fieldMap_.emplace(etsModule->Ident()->Name(), etsModule);
}

static ir::VariableDeclaration *MakeDefaultConstant(public_lib::Context *ctx, ir::Expression *value)
{
    auto *allocator = ctx->Allocator();
    auto *id = ctx->AllocNode<ir::Identifier>(Signatures::REEXPORT_DEFAULT_ANONYMOUSLY, allocator);
    id->SetRange(value->Range());
    auto *binding = ctx->AllocNode<ir::VariableDeclarator>(id, value);
    binding->SetRange(value->Range());
    ArenaVector<ir::VariableDeclarator *> bindings(allocator->Adapter());
    bindings.push_back(binding);
    auto *decl = ctx->AllocNode<ir::VariableDeclaration>(ir::VariableDeclaration::VariableDeclarationKind::CONST,
                                                         allocator, std::move(bindings));
    decl->SetRange(value->Range());
    decl->AddModifiers(ir::ModifierFlags::CONST | ir::ModifierFlags::STATIC | ir::ModifierFlags::PUBLIC);
    return decl;
}

ir::VariableDeclaration *ImportExportDecls::CollectLocalExports(ir::ExportNamedDeclaration *clause)
{
    ir::VariableDeclaration *storage = nullptr;
    exports_.named.clauses.push_back(clause);
    for (auto *spec : clause->Specifiers()) {
        if (spec->DefaultValue() != nullptr) {
            auto *local = ctx_->AllocNode<ir::Identifier>(Signatures::REEXPORT_DEFAULT_ANONYMOUSLY, ctx_->Allocator());
            local->SetRange(spec->DefaultValue()->Range());
            auto *value = spec->BindDefaultValue(local);
            // Duplicate defaults already have a diagnostic. Give them one recovery binding.
            if (fieldMap_.find(local->Name()) == fieldMap_.end()) {
                storage = MakeDefaultConstant(ctx_, value);
                VisitVariableDeclaration(storage);
            }
        }
        bool isDefault = spec->IsDefaultExport() || ir::IsDefaultExported(clause);
        auto name = isDefault ? Signatures::REEXPORT_DEFAULT_ANONYMOUSLY : spec->Exported()->Name();
        AddAlias(name, spec->Local(), clause);
    }
    return storage;
}

void ImportExportDecls::VisitImportDeclaration(ir::ImportDeclaration *importDecl)
{
    if (importDecl->IsModuleImport()) {
        if (auto name = importDecl->SimpleModuleName(); !name.Empty()) {
            imports_.emplace(name, importDecl);
            fieldMap_.emplace(name, importDecl);
        }
        return;
    }
    for (auto *spec : importDecl->Specifiers()) {
        if (auto *local = ir::ImportBinding(spec); local != nullptr) {
            imports_.emplace(local->Name(), spec);
            // Namespace imports create a local declaration. Named imports
            // share the source variable and must leave its visibility alone.
            if (spec->IsImportNamespaceSpecifier()) {
                fieldMap_.emplace(local->Name(), spec);
            }
        }
    }
}

static bool HasDirectExport(const ir::AstNode *node)
{
    if (ir::IsExported(node)) {
        return true;
    }
    // A modifier on the whole statement applies to each of its bindings.
    if (node->IsIdentifier() && node->Parent()->IsDestructuring()) {
        node = node->Parent()->Parent();
    }
    return node->IsVariableDeclarator() && ir::IsExported(node->Parent());
}

void ImportExportDecls::MarkExports()
{
    // Keep declaration spellings in fieldMap_ order, before export lists
    // add visibility. An alias must never publish its original spelling.
    auto const count = std::count_if(fieldMap_.begin(), fieldMap_.end(),
                                     [](auto const &field) { return HasDirectExport(field.second); });
    exports_.named.direct.reserve(count);
    for (auto const &[name, field] : fieldMap_) {
        if (HasDirectExport(field)) {
            exports_.named.direct.push_back(name);
        }
    }
    for (auto &alias : exports_.aliases) {
        auto &entry = alias.second;
        if (entry.declaration->IsExportNamedDeclaration()) {
            auto imported = imports_.find(entry.local);
            if (imported != imports_.end()) {
                entry.importSpecifier = imported->second;
            }
        }
    }
    MarkAliases(exports_.named);
}

void ImportExportDecls::HandleDeclarationUnit(ir::Module *unit, const ir::ClassDefinition *owner)
{
    if (unit->Statements().size() > 1 && unit->Statements().front()->IsModule()) {
        MergeNamespaces(unit, ctx_);
    }
    const auto &exports = unit->Program()->Exports();
    const auto *names = &exports.named;
    if (owner->IsNamespaceTransformed()) {
        const auto &scopes = exports.namespaceExports;
        auto it = std::find_if(scopes.begin(), scopes.end(), [owner](const auto &scope) { return scope.first == owner; });
        if (it == scopes.end()) {
            return;
        }
        names = &it->second;
    }
    if (!names->clauses.empty()) {
        for (auto *statement : unit->Statements()) {
            statement->Accept(this);
        }
        MarkAliases(*names);
    }
}

void ImportExportDecls::MarkAliases(const parser::ModuleExports::Named &names)
{
    for (auto *clause : names.clauses) {
        if (!clause->IsExportNamedDeclaration()) {
            continue;
        }
        for (auto *spec : clause->AsExportNamedDeclaration()->Specifiers()) {
            auto local = spec->Local()->Name();
            auto field = fieldMap_.find(local);
            if (field == fieldMap_.end()) {
                continue;
            }
            if (spec->IsDefaultExport() || ir::IsDefaultExported(clause)) {
                field->second->AddModifiers(ir::ModifierFlags::DEFAULT_EXPORT);
            } else if (spec->Exported()->Name() != local) {
                field->second->AddModifiers(ir::ModifierFlags::EXPORT_WITH_ALIAS);
            } else {
                field->second->AddModifiers(ir::ModifierFlags::EXPORT);
            }
        }
    }
}

}  // namespace ark::es2panda::compiler
