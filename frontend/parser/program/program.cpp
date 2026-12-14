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

#include "ir/ets/module.h"
#include "ir/statements/expressionStatement.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "program.h"
#include "public/public.h"

#include "generated/signatures.h"
#include "varbinder/binder.h"
#include "ir/astDump.h"
#include "ir/base/classDefinition.h"
#include "ir/statements/blockStatement.h"

#include "util/options.h"

#include "util/helpers.h"
#include "util/importPathManager.h"

#include <algorithm>
#include <iterator>
#include <memory>

namespace ark::es2panda::parser {

Program::Program(const util::ImportInfo &importInfo, ArenaAllocator *allocator, varbinder::Binder *varbinder)
    : compilation_(varbinder->GetContext()),
      importInfo_(importInfo),
      allocator_(allocator),
      sourceFile_(util::Path {allocator})
{
    SetBinder(varbinder);

    // NOTE(dkofanov): #32416 remove 'SourceFile' in favor of 'ImportInfo`.
    std::string_view textView {};
    switch (importInfo_.Data().Kind()) {
        case util::ModuleKind::PACKAGE:
        case util::ModuleKind::UNKNOWN:
        case util::ModuleKind::METADATA_DECL:
            textView = "";
            break;
        default:
            textView = importInfo_.Data().DataFor<CacheType::SOURCES>();
    }
    es2panda::SourceFile sf {importInfo_.TextSource(), textView, importInfo_.ResolvedSource(), false};
    SetSource(sf);
}

std::string Program::RelativeFilePath(const public_lib::Context *context) const
{
    if (!Is<util::ModuleKind::MODULE>()) {
        return std::string {ModuleName()};
    }
    auto relPath = util::Helpers::RelPathByStrippingPrefix(
        sourceFile_.GetAbsolutePath().Mutf8(),
        ark::os::GetAbsolutePath(context->config->options->ArkTSConfig().RootDir()));
    return relPath.empty() ? std::string {sourceFile_.GetFileNameWithExtension().Mutf8()} : relPath;
}

std::optional<std::string> Program::TryRelativeFilePathViaArkTsPaths(const public_lib::Context *context) const
{
    if (!Is<util::ModuleKind::MODULE>()) {
        return std::nullopt;
    }

    auto normAbsPath = AbsoluteName().Mutf8();
    std::replace(normAbsPath.begin(), normAbsPath.end(), '\\', '/');
    const auto &path = context->config->options->ArkTSConfig().Paths();
    for (const auto &[key, values] : path) {
        for (const auto &value : values) {
            auto normValue = value;
            std::replace(normValue.begin(), normValue.end(), '\\', '/');
            if (normAbsPath == normValue) {
                auto dotPos = normAbsPath.rfind('.');
                auto ext = (dotPos != std::string::npos) ? normAbsPath.substr(dotPos) : std::string();
                return key + ext;
            }
            if (normValue.back() != '/') {
                normValue += '/';
            }
            if (util::Helpers::StartsWith(normAbsPath, normValue)) {
                return key + "/" + normAbsPath.substr(normValue.size());
            }
        }
    }
    return std::nullopt;
}

std::string_view Program::GetCachedRelativeFilePath(const public_lib::Context *context) const
{
    if (cachedRelativePath_ != nullptr) {
        return *cachedRelativePath_;
    }
    std::string result;
    if (auto viaPaths = TryRelativeFilePathViaArkTsPaths(context)) {
        result = std::move(*viaPaths);
    } else {
        result = RelativeFilePath(context);
    }
    auto *arenaStr = allocator_->New<ArenaString>(result.data(), result.size(), allocator_->Adapter());
    cachedRelativePath_ = arenaStr;
    return *arenaStr;
}

const lexer::LineIndex &Program::GetLineIndex() const
{
    if (lineIndex_ == nullptr) {
        lineIndex_ = std::make_unique<lexer::LineIndex>(sourceCode_);
    }

    return *lineIndex_;
}

void Program::SetBinder(varbinder::Binder *varbinder)
{
    ES2PANDA_ASSERT(varbinder != nullptr);
    binder_ = varbinder;
}

const varbinder::Binder *Program::Binder() const
{
    ES2PANDA_ASSERT(binder_ != nullptr);
    return binder_;
}

varbinder::Binder *Program::Binder()
{
    ES2PANDA_ASSERT(binder_ != nullptr);
    return binder_;
}

bool Program::IsBuiltSimultaneously() const
{
    if (isBuiltSimultaneously_) {
        [[maybe_unused]] auto ctx = compilation_;
        ES2PANDA_ASSERT(ctx->config->options->IsSimultaneous());
        ES2PANDA_ASSERT(ctx->config->options->GetCompilationMode() >= CompilationMode::SIMULTANEOUS);
        return true;
    }
    return false;
}

std::string Program::Dump() const
{
    ir::AstDumper dumper {ast_, SourceCode()};
    return dumper.Str();
}

void Program::DumpSilent() const
{
    [[maybe_unused]] ir::AstDumper dumper {ast_, SourceCode()};
    ES2PANDA_ASSERT(!dumper.Str().empty());
}

varbinder::ClassScope *Program::GlobalClassScope()
{
    ES2PANDA_ASSERT(GlobalClass() != nullptr);
    ES2PANDA_ASSERT(GlobalClass()->Scope() != nullptr);
    return GlobalClass()->Scope()->AsClassScope();
}

const varbinder::ClassScope *Program::GlobalClassScope() const
{
    ES2PANDA_ASSERT(GlobalClass() != nullptr);
    ES2PANDA_ASSERT(GlobalClass()->Scope() != nullptr);
    return GlobalClass()->Scope()->AsClassScope();
}

varbinder::GlobalScope *Program::GlobalScope()
{
    ES2PANDA_ASSERT(ast_->Scope()->IsGlobalScope() || ast_->Scope()->IsModuleScope());
    return static_cast<varbinder::GlobalScope *>(ast_->Scope());
}

const varbinder::GlobalScope *Program::GlobalScope() const
{
    ES2PANDA_ASSERT(ast_->Scope()->IsGlobalScope() || ast_->Scope()->IsModuleScope());
    return static_cast<const varbinder::GlobalScope *>(ast_->Scope());
}

// Obsolete interface
// NOTE(dkofanov): #32416 enforce '=='-consistency between 'moduleInfo_' and 'importInfo_', then remove
// 'moduleInfo_'.
void Program::SetPackageInfo(std::string_view mname, util::ModuleKind kind)
{
    // NOTE(vpukhov): the *unnamed* modules are to be removed entirely
    ES2PANDA_ASSERT((importInfo_.ModuleName() == mname) || mname.empty());
    moduleInfo_.moduleName = std::string(mname);
    moduleInfo_.modulePrefix = mname.empty() ? "" : std::string(mname).append(compiler::Signatures::METHOD_SEPARATOR);
    moduleInfo_.kind = kind;
}

// NOTE(vpukhov): #31581: the flags should be set by the build system
// NOTE(dkofanov): Ensures declaration module contain only declarations.
// However, this condition may be broken by '->Ast()->AddStatement' for example.
void Program::VerifyDeclarationModule()
{
    ES2PANDA_ASSERT(ast_ != nullptr);
    if (!IsDeclarationModule()) {
        return;
    }
    ES2PANDA_ASSERT(!Is<util::ModuleKind::PACKAGE>());
    for (auto stmt : Ast()->Statements()) {
        // NOTE(dkofanov): asserts should be replaced with diagnostics.
        if (stmt->IsExpressionStatement()) {
            ES2PANDA_ASSERT(stmt->AsExpressionStatement()->GetExpression()->AsStringLiteral()->Str() ==
                            compiler::Signatures::STATIC_PROGRAM_FLAG);
            continue;
        }

        if (stmt->HasAnyModifier(ir::ModifierFlags::DECLARE) || stmt->IsTSTypeAliasDeclaration() || stmt->IsResolvedImportDeclaration() ||
            stmt->IsExportNamedDeclaration() || stmt->IsReExportDeclaration() || stmt->IsTSInterfaceDeclaration()) {
            continue;
        }
        stmt->AddModifiers(ir::ModifierFlags::DECLARE);
    }
}

bool Program::IsWarningSuppressed(size_t sourceIndex, uint32_t warningId) const
{
    return FindWarningSuppression(sourceIndex, warningId) != nullptr;
}

const Program::WarningSuppression *Program::FindWarningSuppression(size_t sourceIndex, uint32_t warningId) const
{
    auto it = warningSuppressions_.upper_bound(sourceIndex);
    if (it == warningSuppressions_.begin()) {
        return nullptr;
    }
    const auto &[lineStart, line] = *std::prev(it);
    if (lineStart == sourceCode_.size() || sourceIndex > line.end) {
        return nullptr;
    }
    const auto warning = std::find_if(line.warnings.begin(), line.warnings.end(),
                                      [warningId](const auto &entry) { return entry.id == warningId; });
    return warning != line.warnings.end() ? &*warning : nullptr;
}

void Program::AddNodeToNolintCollection(const ir::AstNode *node, const std::set<Warnings> &warningsCollection)
{
    ArenaSet<Warnings> tmp(allocator_->Adapter());
    tmp.insert(warningsCollection.begin(), warningsCollection.end());
    etsnolintCollection_.insert({node, tmp});
}

bool Program::NodeContainsNolint(const ir::AstNode *node, Warnings warning)
{
    auto nodeEtsnolints = etsnolintCollection_.find(node);
    if (nodeEtsnolints == etsnolintCollection_.end()) {
        return false;
    }

    return nodeEtsnolints->second.find(warning) != nodeEtsnolints->second.end();
}

void Program::SetASTChecked()
{
    isAstChecked_ = true;
}

void Program::RemoveAstChecked()
{
    isAstChecked_ = false;
}

bool Program::IsASTChecked()
{
    return isAstChecked_;
}

void Program::Clear()
{
    ResetAst();
    RemoveASTLowered();
    SetProgramModified(true);
    Binder()->CleanScopesAndRecordTables(this);
    GetExternalDecls()->Direct().clear();
    GetExternalDecls()->Get<ModuleKind::MODULE>().clear();
    GetExternalDecls()->Get<ModuleKind::SOURCE_DECL>().clear();
}

void Program::PromoteToMainProgram(public_lib::Context *ctx)
{
    auto *oldMain = ctx->parserProgram;
    // NOTE(dkofanov): externals sources should be bound to context, not programs.
    ES2PANDA_ASSERT(Is<util::ModuleKind::PACKAGE>());
    ES2PANDA_ASSERT(GetExternalDecls()->Empty());

    auto *packages = &oldMain->externalDecls_.Get<ModuleKind::PACKAGE>();
    auto toRemove = std::find(packages->begin(), packages->end(), this);
    // NOTE(dkofanov): the later 'if' should be an assert. The case handled by 'if' relates to the broken functionality
    // of 'PackageDeclaration' expressed in `EnsurePackageIsRegisteredByPackageFraction`.
    if (toRemove != packages->end()) {
        packages->erase(toRemove);
    }

    externalDecls_.transitiveExternals_ = std::move(oldMain->externalDecls_.transitiveExternals_);
    externalDecls_.direct_ = std::move(oldMain->externalDecls_.direct_);

    oldMain->externalDecls_ = ExternalDecls();
    ctx->parserProgram = this;
}

Program::~Program()  // NOLINT(modernize-use-equals-default)
{
#ifndef NDEBUG
    poisonValue_ = 0;
#endif
}

ir::ClassDefinition *Program::GlobalClass()
{
    return ast_->AsModule()->GlobalClass();
}

const ir::ClassDefinition *Program::GlobalClass() const
{
    return ast_->AsModule()->GlobalClass();
}

void Program::SetGlobalClass(ir::ClassDefinition *globalClass)
{
    ast_->AsModule()->SetGlobalClass(globalClass);
}

// This shouldn't try insert package fractions to packages.
template <util::ModuleKind... KINDS>
void ExternalDeclsImpl<KINDS...>::Add(Program *progToInsert)
{
    auto inserter = [progToInsert](auto &submap) {
        // CC-OFFNXT(G.NAM.03-CPP) project code style
        constexpr auto submapKind = GetModuleKindFromSubmapType<decltype(submap)>();
        if (progToInsert->Is<submapKind>()) {
            submap.push_back(progToInsert->As<submapKind>());
        }
    };

    VisitSubmaps(inserter);
}

using ModuleKind = util::ModuleKind;
template class ExternalDeclsImpl<ModuleKind::MODULE, ModuleKind::SOURCE_DECL, ModuleKind::PACKAGE,
                                 ModuleKind::CACHE_DECL, ModuleKind::METADATA_DECL>;

}  // namespace ark::es2panda::parser
