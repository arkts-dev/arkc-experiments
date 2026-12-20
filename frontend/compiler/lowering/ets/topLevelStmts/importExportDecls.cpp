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
#include "compiler/lowering/util.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/ets/destructuring.h"
#include "ir/ets/module.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/expressions/identifier.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDefaultSpecifier.h"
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
#include "util/helpers.h"

#include <algorithm>

namespace ark::es2panda::compiler {

static std::string GetArkruntimeImports()
{
    std::string importString = "import {stub, annotation";
    for (auto name : Signatures::ARKRUNTIME_CLASS_IMPORTS) {
        importString.append(", ").append(name);
    }
    importString += "} from 'arkruntime';";
    return importString;
}

void ImportExportDecls::IntroduceStdlibImportProgram()
{
    std::string importStdlibFile;
    for (const auto &path : util::Helpers::StdLib()) {
        if (path == "arkruntime") {
            importStdlibFile += GetArkruntimeImports();
            continue;
        }
        if (!util::Helpers::IsPreludePackage(path) && !ctx_->config->options->IsGenStdlib()) {
            continue;
        }
        importStdlibFile += "import * from \"" + path + "\";";
    }
    auto stdlibImportProgram = parser_->IntroduceStdlibImportProgram(std::move(importStdlibFile));
    ArenaVector<ir::ResolvedImportDeclaration *> imports(ctx_->allocator->Adapter());
    const auto *importManager = parser_->GetImportPathManager();
    for (auto *statement : stdlibImportProgram->Ast()->Statements()) {
        if (!statement->IsResolvedImportDeclaration()) {
            continue;
        }
        auto *import = statement->AsResolvedImportDeclaration();
        if (import->Source()->Str().Is("arkruntime")) {
            for (auto *specifier : import->Specifiers()) {
                auto *named = specifier->AsImportSpecifier();
                named->Local()->SetName(ArkruntimeImportName(named->Imported()->Name(), ctx_->Allocator()));
            }
        }
        imports.push_back(import);
    }

    if (UNLIKELY(ctx_->config->options->IsGenStdlib())) {
        for (const auto *import : imports) {
            auto prog = importManager->SearchResolved(import->ImportInfo());
            if (prog != nullptr && prog->GetModuleKind() == util::ModuleKind::CACHE_DECL) {
                auto resolved = import->ResolvedSource();
                ctx_->diagnosticEngine->LogDiagnostic(diagnostic::GEN_STDLIB_DECLS,
                                                      util::DiagnosticMessageParams {resolved}, import->Start());
            }
        }
    }
    imports.erase(std::remove_if(imports.begin(), imports.end(),
                                 [](const auto *import) { return !util::Helpers::IsPreludePackage(import->Source()->Str().Utf8()); }),
                  imports.end());
    ctx_->parserProgram->Binder()->SetDefaultImports(std::move(imports));
}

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
            ctx->parser->LogError(diagnostic::NAMESPACE_MERGE_ERROR, {name.Mutf8()}, ns->Start());
        }
        if (first->HasAnnotations() && ns->HasAnnotations()) {
            ctx->parser->LogError(diagnostic::NAMESPACE_ANNOTATION_CONFLICT, {name.Mutf8()}, ns->Start());
        } else if (ns->HasAnnotations()) {
            first->SetAnnotations(std::move(ns->AnnotationsForUpdate()));
        }
        first->AddStatements(ns->Statements());
        return true;
    };
    auto &body = module->StatementsForUpdates();
    body.erase(std::remove_if(body.begin(), body.end(), merge), body.end());
}

void ImportExportDecls::AddAlias(util::StringView name, const ir::Identifier *local, const ir::AstNode *declaration)
{
    auto [it, inserted] = exports_.aliases.emplace(name, parser::ModuleExports::Alias {local->Name(), declaration});
    if (inserted) {
        return;
    }
    // Two forwarding declarations can reach the same binding under different
    // names, or different bindings under the same name. The binder compares them.
    if (declaration->IsResolvedImportDeclaration() && it->second.declaration->IsResolvedImportDeclaration()) {
        return;
    }
    if (it->second.local == local->Name()) {
        parser_->DiagnosticEngine().LogDiagnostic(diagnostic::DUPLICATE_EXPORT_ALIASES, util::DiagnosticMessageParams {name},
                                                  local->Start());
    } else {
        parser_->LogError(diagnostic::CANNOT_EXPORT_DIFFERENT_OBJECTS_WITH_SAME_NAME, {name.Mutf8()}, local->Start());
    }
}

void ImportExportDecls::ProcessScope(ir::Module *module)
{
    MergeNamespaces(module, ctx_);
    bool hasDefault = false;
    for (auto *stmt : module->Statements()) {
        if (stmt->HasAnyModifier(ir::ModifierFlags::DEFAULT_EXPORT)) {
            if (hasDefault) {
                parser_->DiagnosticEngine().LogDiagnostic(diagnostic::MULTIPLE_DEFAULT_EXPORTS,
                                                          util::DiagnosticMessageParams {}, stmt->Start());
            }
            hasDefault = true;
        }
        if (stmt->IsModule()) {
            ImportExportDecls(ctx_).ProcessScope(stmt->AsModule());
        }
        stmt->Accept(this);
        if (stmt->IsReExportDeclaration()) {
            auto *import = stmt->AsReExportDeclaration()->GetResolvedImportDeclarations();
            if (!import->IsValid()) {
                continue;
            }
            exports_.reExports.push_back(stmt->AsReExportDeclaration());
            for (auto *spec : import->Specifiers()) {
                if (spec->IsImportSpecifier()) {
                    auto *item = spec->AsImportSpecifier();
                    AddAlias(item->Local()->Name(), item->Imported(), import);
                } else if (spec->IsImportNamespaceSpecifier()) {
                    auto *local = spec->AsImportNamespaceSpecifier()->Local();
                    if (!local->Name().Empty()) {
                        AddAlias(local->Name(), local, spec);
                    }
                }
            }
        }
    }
    VerifyExports();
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
    program->SetExports(std::move(exports_));
}

void ImportExportDecls::VisitFunctionDeclaration(ir::FunctionDeclaration *funcDecl)
{
    fieldMap_.emplace(funcDecl->Function()->Id()->Name(), funcDecl->Function());
}

void ImportExportDecls::VisitVariableDeclaration(ir::VariableDeclaration *varDecl)
{
    for (auto *decl : varDecl->Declarators()) {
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
    if (ir::IsExported(typeAliasDecl) || ir::IsDefaultExported(typeAliasDecl)) {
        auto *id = typeAliasDecl->Id()->AsIdentifier();
        AddAlias(id->Name(), id, typeAliasDecl);
    }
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

void ImportExportDecls::VisitExportNamedDeclaration(ir::ExportNamedDeclaration *exportDecl)
{
    if (exportDecl->Specifiers().empty()) {
        parser_->LogError(diagnostic::EMPTY_EXPORT_SPECIFIER_LIST, {}, exportDecl->Start());
        return;
    }

    exports_.declarations.push_back(exportDecl);
    for (auto *spec : exportDecl->Specifiers()) {
        if (ir::IsDefaultExported(exportDecl) && spec != exportDecl->Specifiers().front()) {
            parser_->LogError(diagnostic::EXPORT_DEFAULT_WITH_MUPLTIPLE_SPECIFIER, {}, exportDecl->Start());
            break;
        }
        AddAlias(spec->Local()->Name(), spec->Exported(), exportDecl);
    }
}

void ImportExportDecls::VisitResolvedImportDeclaration(ir::ResolvedImportDeclaration *importDecl)
{
    for (auto *spec : importDecl->Specifiers()) {
        if (spec->IsImportSpecifier()) {
            imports_.emplace(spec->AsImportSpecifier()->Local()->Name(), spec);
        } else if (spec->IsImportDefaultSpecifier()) {
            imports_.emplace(spec->AsImportDefaultSpecifier()->Local()->Name(), spec);
        } else if (spec->IsImportNamespaceSpecifier()) {
            imports_.emplace(spec->AsImportNamespaceSpecifier()->Local()->Name(), spec);
        }
    }
}

static bool HasDirectExport(const ir::AstNode *node)
{
    if (ir::IsExported(node) || ir::IsDefaultExported(node)) {
        return true;
    }
    // A modifier on the whole statement applies to each of its bindings.
    if (node->IsIdentifier() && node->Parent()->IsDestructuring()) {
        node = node->Parent()->Parent();
    }
    return node->IsVariableDeclarator() && ir::IsExported(node->Parent());
}

void ImportExportDecls::VerifyExports()
{
    for (auto *declaration : exports_.declarations) {
        for (auto *spec : declaration->Specifiers()) {
            auto name = spec->Local()->Name();
            auto local = spec->Exported()->Name();
            auto start = spec->Local()->Start();
            auto field = fieldMap_.find(local);
            if (field == fieldMap_.end()) {
                auto imported = imports_.find(local);
                if (imported == imports_.end()) {
                    parser_->LogError(diagnostic::CAN_NOT_FIND_NAME_TO_EXPORT, {local}, start);
                } else if (!imported->second->IsImportNamespaceSpecifier()) {
                    exports_.aliases.at(name).importSpecifier = imported->second;
                }
                continue;
            }

            auto *node = field->second;
            if (name == local) {
                node->AddModifiers(ir::IsDefaultExported(declaration) ? ir::ModifierFlags::DEFAULT_EXPORT
                                                                      : ir::ModifierFlags::EXPORT);
                continue;
            }
            if (node->IsAnnotationDeclaration()) {
                parser_->LogError(diagnostic::CAN_NOT_RENAME_ANNOTATION, {local}, start);
            }
            auto other = fieldMap_.find(name);
            if (other != fieldMap_.end() && HasDirectExport(other->second)) {
                parser_->LogError(diagnostic::DUPLICATE_EXPORT_NAME, {name.Mutf8()}, start);
            }
            node->AddModifiers(ir::ModifierFlags::EXPORT_WITH_ALIAS);
        }
    }
}

}  // namespace ark::es2panda::compiler
