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

#ifndef PANDA_IMPORTEXPORTDECLS_H
#define PANDA_IMPORTEXPORTDECLS_H

#include "ir/visitor/IterateAstVisitor.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"

#include <map>

namespace ark::es2panda::compiler {

class ImportExportDecls final : ir::visitor::EmptyAstVisitor {
public:
    explicit ImportExportDecls(public_lib::Context *ctx) : parser_(ctx->parser), ctx_(ctx) {}

    void HandleGlobalStmts(parser::Program *program);
    void HandleNamespace(parser::Program *program, ir::Module *ns, ir::ClassDefinition *owner);
    void HandleDeclarationUnit(ir::Module *unit, const ir::ClassDefinition *owner);

private:
    void ProcessScope(ir::Module *module);
    void AddAlias(util::StringView name, const ir::Identifier *local, const ir::AstNode *declaration);
    void MarkExports();
    void MarkAliases(const parser::ModuleExports::Named &names);

    void VisitFunctionDeclaration(ir::FunctionDeclaration *funcDecl) override;
    void VisitVariableDeclaration(ir::VariableDeclaration *varDecl) override;
    ir::VariableDeclaration *CollectLocalExports(ir::ExportNamedDeclaration *clause);
    void VisitClassDeclaration(ir::ClassDeclaration *classDecl) override;
    void VisitTSEnumDeclaration(ir::TSEnumDeclaration *enumDecl) override;
    void VisitTSTypeAliasDeclaration(ir::TSTypeAliasDeclaration *typeAliasDecl) override;
    void VisitTSInterfaceDeclaration(ir::TSInterfaceDeclaration *interfaceDecl) override;
    void VisitImportDeclaration(ir::ImportDeclaration *importDecl) override;
    void VisitAnnotationDeclaration(ir::AnnotationDeclaration *annotationDecl) override;
    void VisitModule(ir::Module *etsModule) override;

    parser::Parser *const parser_;
    public_lib::Context *const ctx_;
    parser::ModuleExports exports_;
    std::map<util::StringView, ir::AstNode *> fieldMap_;
    std::map<util::StringView, const ir::AstNode *> imports_;
};
}  // namespace ark::es2panda::compiler

#endif  // PANDA_IMPORTEXPORTDECLS_H
