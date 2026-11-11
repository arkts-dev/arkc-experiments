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

#include "util/helpers.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/ets/etsDestructuring.h"
#include "ir/ets/etsImportDeclaration.h"
#include "ir/ets/etsModule.h"
#include "ir/expressions/identifier.h"
#include "ir/module/exportNamedDeclaration.h"
#include "ir/statement.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/functionDeclaration.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "compiler/lowering/ets/topLevelStmts/importExportDecls.h"
#include "generated/diagnostic.h"
#include "compiler/lowering/util.h"

namespace ark::es2panda::compiler {

static std::string GetArkruntimeImports()
{
    static std::array IMPORTED_NAMES = {std::string_view("stub"), std::string_view("annotation")};

    std::string importString = "import {";
    for (const auto &name : IMPORTED_NAMES) {
        importString +=
            std::string(name) + " as " + std::string(ARKRUNTIME_IMPORT_ALIAS_PREFIX) + std::string(name) + ", ";
    }
    importString += "} from \'arkruntime\';";
    return importString;
}

void ImportExportDecls::IntroduceStdlibImportProgram()
{
    std::string importStdlibFile;
    for (const auto &path : util::Helpers::StdLib()) {
        if (path == "std/math/consts") {
            // NOTE(dkofanov): for some reason, 'consts.ets' is imported manually in stdlib sources.
            // Without this 'if', definitions from this file are emitted to each file, polluting global namespace.
            // The 'math.ets' has the same problem, but due to it has tests which use, for instance, a global
            // 'abs()' function, it is not skipped for now.
            continue;
        }
        if (path == "arkruntime") {
            /*
             * NOTE(knazarov): workaround to be able to work with arkruntime entities
             * in lowerings. Needs to be reworked, since it may lead to user name collisions
             * or exploitations by users. Currently, we are unable to:
             * 1. import * as Ident from 'arkruntime', since `AddImportNamespaceSpecifiersToTopBindings`
             *    does not account correctly for this case
             * 2. import * as %%gensym%%, since parser will reject such symbols
             * When both these blockers are resolved, this line should be reworked to the
             * importStdlibFile += "import * as %%arkruntime%% from \'arkruntime\';";
             */
            importStdlibFile += GetArkruntimeImports();
            continue;
        }
        importStdlibFile += "import * from \"" + path + "\";";
    }
    auto stdlibImportProgram = parser_->IntroduceStdlibImportProgram(std::move(importStdlibFile));
    ArenaVector<ir::ETSImportDeclaration *> imports(varbinder_->Allocator()->Adapter());
    const auto *importManager = parser_->GetImportPathManager();
    for (auto *statement : stdlibImportProgram->Ast()->Statements()) {
        if (statement->IsETSImportDeclaration()) {
            imports.push_back(statement->AsETSImportDeclaration());
        }
    }

    if (UNLIKELY(ctx_->config->options->IsGenStdlib())) {
        for (const auto *import : imports) {
            auto prog = importManager->SearchResolved(import->ImportInfo());
            if (prog->GetModuleKind() == util::ModuleKind::ETSCACHE_DECL) {
                auto resolved = import->ResolvedSource();
                ctx_->diagnosticEngine->LogDiagnostic(diagnostic::GEN_STDLIB_DECLS,
                                                      util::DiagnosticMessageParams {resolved}, import->Start());
            }
        }
    }
    varbinder_->SetDefaultImports(std::move(imports));
}

void ImportExportDecls::AddSelectiveExportAlias(parser::Program *program, const ir::Statement *stmt,
                                                const ir::AstNode *spec)
{
    if (spec->IsImportSpecifier() &&
        !varbinder_->AddSelectiveExportAlias(
            parser_, program->SourceFilePath(), spec->AsImportSpecifier()->Imported()->Name(),
            spec->AsImportSpecifier()->Local(), stmt->AsETSReExportDeclaration()->GetETSImportDeclarations())) {
        return;
    }
    if (spec->IsImportNamespaceSpecifier()) {
        auto localName = spec->AsImportNamespaceSpecifier()->Local()->Name();
        if (!localName.Empty() &&
            !varbinder_->AddSelectiveExportAlias(parser_, program->SourceFilePath(), localName,
                                                 spec->AsImportNamespaceSpecifier()->Local(),
                                                 stmt->AsETSReExportDeclaration()->GetETSImportDeclarations())) {
            return;
        }
    }
}

void ImportExportDecls::ProcessProgramStatements(parser::Program *program,
                                                 const ArenaVector<ir::Statement *> &statements)
{
    auto processReExportDefaultSpecifier = [this, program](const auto *stmt) -> void {
        for (const auto *spec : stmt->AsETSReExportDeclaration()->GetETSImportDeclarations()->Specifiers()) {
            AddSelectiveExportAlias(program, stmt, spec);
        }
    };
    for (auto stmt : statements) {
        if (stmt->IsETSModule()) {
            SavedImportExportDeclsContext savedContext(this, program);
            ProcessProgramStatements(program, stmt->AsETSModule()->Statements());
            VerifyCollectedExportName(program);
            std::move(savedContext).RecoverExportAliasMultimap();
        }
        stmt->Accept(this);
        if (stmt->IsExportNamedDeclaration()) {
            PopulateAliasMap(stmt->AsExportNamedDeclaration(), program->SourceFilePath());
        }
        if (stmt->IsETSReExportDeclaration()) {
            processReExportDefaultSpecifier(stmt);
        }
        if (stmt->IsTSTypeAliasDeclaration() && (stmt->IsExported() || stmt->IsDefaultExported())) {
            PopulateAliasMap(stmt->AsTSTypeAliasDeclaration(), program->SourceFilePath());
        }
    }
}

static bool ProgramFileNameLessThan(const parser::Program *a, const parser::Program *b)
{
    return a->FileName().Mutf8() < b->FileName().Mutf8();
}

void ImportExportDecls::HandleGlobalStmts(parser::Program *program)
{
    VerifySingleExportDefault(program);
    VerifyTypeExports(program);

    if (program->Is<util::ModuleKind::PACKAGE>()) {
        auto fractions = program->As<util::ModuleKind::PACKAGE>()->GetUnmergedPackagePrograms();
        std::sort(fractions.begin(), fractions.end(), ProgramFileNameLessThan);
    }

    program->MaybeIteratePackage([this](parser::Program *prog) {
        if (!prog->IsASTLowered()) {
            PreMergeNamespaces(prog);
        }
        SavedImportExportDeclsContext savedContext(this, prog);
        ProcessProgramStatements(prog, prog->Ast()->Statements());
        VerifyCollectedExportName(prog);
    });
}

void ImportExportDecls::PopulateAliasMap(const ir::ExportNamedDeclaration *decl, const util::StringView &path)
{
    for (auto spec : decl->Specifiers()) {
        if (!varbinder_->AddSelectiveExportAlias(parser_, path, spec->Local()->Name(), spec->Exported(), decl)) {
            parser_->LogError(diagnostic::CANNOT_EXPORT_DIFFERENT_OBJECTS_WITH_SAME_NAME,
                              {spec->Local()->Name().Mutf8()}, spec->Exported()->Start());
            lastExportErrorPos_ = lexer::SourcePosition();
        }
    }
}

void ImportExportDecls::AddExportFlags(ir::AstNode *node, util::StringView originalFieldName, bool exportedWithAlias)
{
    if (exportedWithAlias) {
        node->AddModifier(ir::ModifierFlags::EXPORT_WITH_ALIAS);
        return;
    }
    if (originalFieldName == exportDefaultName_) {
        node->AddModifier(ir::ModifierFlags::DEFAULT_EXPORT);
    } else {
        node->AddModifier(ir::ModifierFlags::EXPORT);
    }
}
void ImportExportDecls::PopulateAliasMap(const ir::TSTypeAliasDeclaration *decl, const util::StringView &path)
{
    if (!varbinder_->AddSelectiveExportAlias(parser_, path, decl->Id()->AsIdentifier()->Name(),
                                             decl->Id()->AsIdentifier(), decl)) {
        parser_->LogError(diagnostic::CANNOT_EXPORT_DIFFERENT_OBJECTS_WITH_SAME_NAME,
                          {decl->Id()->AsIdentifier()->Name().Mutf8()}, lastExportErrorPos_);
        lastExportErrorPos_ = lexer::SourcePosition();
    }
}

void ImportExportDecls::HandleSelectiveExportWithAlias(util::StringView originalFieldName, util::StringView exportName,
                                                       lexer::SourcePosition startLoc)
{
    bool exportedWithAlias = exportName != originalFieldName;

    auto fieldItem = fieldMap_.find(originalFieldName);
    ir::VariableDeclarator *variableDeclarator = nullptr;
    if (fieldItem != fieldMap_.end()) {
        ir::AstNode *field = fieldItem->second;
        if (field->IsVariableDeclaration()) {
            variableDeclarator = field->AsVariableDeclaration()->GetDeclaratorByName(originalFieldName);
            ES2PANDA_ASSERT(variableDeclarator != nullptr);
        }

        if (variableDeclarator != nullptr) {
            AddExportFlags(variableDeclarator, originalFieldName, exportedWithAlias);
        } else {
            AddExportFlags(field, originalFieldName, exportedWithAlias);
        }
    }

    if (exportedWithAlias) {
        if (auto declItem = fieldMap_.find(exportName); declItem != fieldMap_.end()) {
            // Checking for the alias might be unnecessary, because explicit exports cannot
            // have an alias yet.
            bool alreadyExported = ((declItem->second->Modifiers() & ir::ModifierFlags::EXPORTED) != 0) &&
                                   !declItem->second->HasExportAlias();
            if (!alreadyExported && declItem->second->IsVariableDeclaration()) {
                auto declarator = declItem->second->AsVariableDeclaration()->GetDeclaratorByName(exportName);
                ES2PANDA_ASSERT(declarator != nullptr);
                alreadyExported |=
                    ((declarator->Modifiers() & ir::ModifierFlags::EXPORTED) != 0) && !declarator->HasExportAlias();
            }
            if (alreadyExported) {
                parser_->LogError(diagnostic::DUPLICATE_EXPORT_NAME, {exportName.Mutf8()}, startLoc);
            }
        }
    }
}

void ImportExportDecls::VisitFunctionDeclaration(ir::FunctionDeclaration *funcDecl)
{
    fieldMap_.emplace(funcDecl->Function()->Id()->Name(), funcDecl->Function());
}

void ImportExportDecls::ProcessDestructuringElements(ir::ETSDestructuring *destructuring,
                                                     ir::VariableDeclaration *varDecl)
{
    for (auto *elem : destructuring->Elements()) {
        if (elem->IsOmittedExpression()) {
            continue;
        }
        if (elem->IsRestElement() || elem->IsAssignmentPattern() || elem->IsArrayPattern()) {
            continue;
        }
        ES2PANDA_ASSERT(elem->IsIdentifier());
        fieldMap_.emplace(elem->AsIdentifier()->Name(), varDecl);
    }
}

void ImportExportDecls::VisitOverloadDeclaration(ir::OverloadDeclaration *overloadDeclaration)
{
    fieldMap_.emplace(overloadDeclaration->Id()->Name(), overloadDeclaration);
}

void ImportExportDecls::VisitVariableDeclaration(ir::VariableDeclaration *varDecl)
{
    for (const auto &decl : varDecl->Declarators()) {
        if (decl->Id()->IsETSDestructuring()) {
            ProcessDestructuringElements(decl->Id()->AsETSDestructuring(), varDecl);
            continue;
        }

        fieldMap_.emplace(decl->Id()->AsIdentifier()->Name(), varDecl);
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

void ImportExportDecls::VisitETSModule(ir::ETSModule *etsModule)
{
    if (etsModule->IsETSScript()) {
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

    // Lambda function to avoid extra nested level.
    auto const logError = [this, exportDecl](ir::Identifier const *const local) -> void {
        if (!exportDefaultName_.Is(local->Name().Utf8())) {
            parser_->LogError(diagnostic::EXPORT_DEFAULT_WITH_MUPLTIPLE_SPECIFIER, {}, exportDecl->Start());
        }
    };

    bool const isDefault = (exportDecl->Modifiers() & ir::ModifierFlags::DEFAULT_EXPORT) !=
                           static_cast<std::underlying_type_t<ir::ModifierFlags>>(0U);

    for (auto spec : exportDecl->Specifiers()) {
        auto const *const local = spec->Local();
        // If this was enterred more than once, CTE must has been logged in parser.
        if (isDefault) {
            if (exportDefaultName_ != nullptr) {
                logError(local);
                continue;
            }
            exportDefaultName_ = local->Name();
        }
        exportNameMap_.emplace(local->Name(), local->Start());
    }
}

void ImportExportDecls::VisitETSImportDeclaration(ir::ETSImportDeclaration *importDecl)
{
    for (ir::AstNode *spec : importDecl->AsETSImportDeclaration()->Specifiers()) {
        if (spec->IsImportSpecifier()) {
            importedSpecifiersForExportCheck_.emplace(spec->AsImportSpecifier()->Local()->Name(),
                                                      spec->AsImportSpecifier()->Imported()->Name());
        } else if (spec->IsImportDefaultSpecifier()) {
            importedSpecifiersForExportCheck_.emplace(spec->AsImportDefaultSpecifier()->Local()->Name(),
                                                      spec->AsImportDefaultSpecifier()->Local()->Name());
        } else if (spec->IsImportNamespaceSpecifier()) {
            importedSpecifiersForExportCheck_.emplace(spec->AsImportNamespaceSpecifier()->Local()->Name(),
                                                      spec->AsImportNamespaceSpecifier()->Local()->Name());
        } else if (spec->IsExpression() && spec->AsExpression()->IsBrokenExpression()) {
            continue;
        } else {
            ES2PANDA_UNREACHABLE();
        }
    }
}

void ImportExportDecls::HandleSimpleType(std::set<util::StringView> &exportedStatements, ir::Statement *stmt,
                                         util::StringView name)
{
    if (stmt->IsExported()) {
        exportedStatements.insert(name);
    }
}

void ImportExportDecls::VerifyTypeExports(parser::Program *program)
{
    std::set<util::StringView> exportedStatements;
    std::map<util::StringView, ir::AstNode *> typesMap;

    program->MaybeIteratePackage([this, &exportedStatements, &typesMap](parser::Program *prog) {
        for (auto stmt : prog->Ast()->Statements()) {
            VerifyType(stmt, exportedStatements, typesMap);
        }
    });
}

void ImportExportDecls::VerifyType(ir::Statement *stmt, std::set<util::StringView> &exportedStatements,
                                   std::map<util::StringView, ir::AstNode *> &typesMap)
{
    if (stmt->IsClassDeclaration()) {
        if (!stmt->IsDeclare() && stmt->AsClassDeclaration()->Definition()->Language().IsDynamic()) {
            parser_->LogError(diagnostic::EXPORT_WITHOUT_DECLARE_IN_DECL_MODULE, {}, stmt->Start());
        }
        typesMap.insert({stmt->AsClassDeclaration()->Definition()->Ident()->Name(), stmt});
        return HandleSimpleType(exportedStatements, stmt, stmt->AsClassDeclaration()->Definition()->Ident()->Name());
    }

    if (stmt->IsTSInterfaceDeclaration()) {
        if (!stmt->IsDeclare() && stmt->AsTSInterfaceDeclaration()->Language().IsDynamic()) {
            parser_->LogError(diagnostic::EXPORT_WITHOUT_DECLARE_IN_DECL_MODULE, {}, stmt->Start());
        }
        typesMap.insert({stmt->AsTSInterfaceDeclaration()->Id()->Name(), stmt});
        return HandleSimpleType(exportedStatements, stmt, stmt->AsTSInterfaceDeclaration()->Id()->Name());
    }

    if (stmt->IsTSTypeAliasDeclaration()) {
        typesMap.insert({stmt->AsTSTypeAliasDeclaration()->Id()->Name(), stmt});
        return HandleSimpleType(exportedStatements, stmt, stmt->AsTSTypeAliasDeclaration()->Id()->Name());
    }
}

void ImportExportDecls::VerifySingleExportDefault(parser::Program *program)
{
    bool metDefaultExport = false;
    auto &logger = parser_->DiagnosticEngine();
    auto verifyDefault = [&metDefaultExport, &logger](ir::Statement *stmt) {
        if ((stmt->Modifiers() & ir::ModifierFlags::DEFAULT_EXPORT) == 0) {
            return;
        }
        if (metDefaultExport) {
            logger.LogDiagnostic(diagnostic::MULTIPLE_DEFAULT_EXPORTS, util::DiagnosticMessageParams {}, stmt->Start());
        }
        metDefaultExport = true;
    };

    program->MaybeIteratePackage([&verifyDefault, &metDefaultExport](parser::Program *prog) {
        for (auto stmt : prog->Ast()->Statements()) {
            verifyDefault(stmt);
        }
        metDefaultExport = false;
    });
}

void ImportExportDecls::VerifyCollectedExportName(const parser::Program *program)
{
    for (auto const &[exportName, startLoc] : exportNameMap_) {
        const bool isType = exportedTypes_.find(exportName) != exportedTypes_.end();
        util::StringView middleName = varbinder_->FindNameInAliasMap(program->SourceFilePath(), exportName);
        ES2PANDA_ASSERT(!middleName.Empty());
        auto originNameIt = importedSpecifiersForExportCheck_.find(middleName);
        auto originalName = originNameIt != importedSpecifiersForExportCheck_.end() ? originNameIt->second : middleName;
        auto result = fieldMap_.find(originalName);
        if (result == fieldMap_.end() && !isType && originNameIt == importedSpecifiersForExportCheck_.end()) {
            parser_->LogError(diagnostic::CAN_NOT_FIND_NAME_TO_EXPORT, {originalName}, startLoc);
        }
        if (result != fieldMap_.end() && result->second->IsAnnotationDeclaration() && exportName != originalName) {
            parser_->LogError(diagnostic::CAN_NOT_RENAME_ANNOTATION, {originalName}, startLoc);
        }
        if (!isType) {
            HandleSelectiveExportWithAlias(originalName, exportName, startLoc);
        }
    }
}

void ImportExportDecls::PreMergeNamespaces(parser::Program *program)
{
    bool hasChange = true;

    std::function<void(ir::AstNode *)> merge = [ctx = ctx_, &program, &hasChange, &merge](ir::AstNode *ast) {
        if (ast->IsClassDeclaration() && ast->AsClassDeclaration()->Definition()->IsNamespaceTransformed()) {
            ast->Iterate(merge);
            return;
        }
        if (!ast->IsETSModule()) {
            return;
        }

        ArenaVector<ir::ETSModule *> namespaces(program->Allocator()->Adapter());
        auto &body = ast->AsETSModule()->StatementsForUpdates();
        auto originalSize = body.size();

        EjectNamespacesFromStatementsVector(&body, &namespaces);
        GlobalClassHandler::MergeNamespace(namespaces, ctx);

        for (auto ns : namespaces) {
            body.emplace_back(ns);
        }
        hasChange |= (originalSize != body.size());

        ast->Iterate(merge);
    };

    while (hasChange) {
        hasChange = false;
        merge(program->Ast());
    }
}
}  // namespace ark::es2panda::compiler
