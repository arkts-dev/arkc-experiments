/**
 * Copyright (c) 2024 Huawei Device Co., Ltd.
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

#include "assembler/assembly-program.h"
#include "checker/checker.h"
#include "checker_test.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/typeNode.h"

#include <algorithm>

namespace test::utils {

void CheckerTest::SetUpTestCase()
{
    // Several fixture suites can share one native executable and run in any
    // order. They borrow the process allocator; none owns a second initialization.
    if (!ark::es2panda::ScopedAllocatorsManager::IsInitialized()) {
        ark::es2panda::ScopedAllocatorsManager::Initialize();
    }
}

bool CheckerTest::RunPhases(std::string_view fileName, std::string_view src, const CheckHook &afterCheck,
                            const CheckHook &beforeCheck)
{
    const char *const path = es2pandaPath_.c_str();
    options_ = std::make_unique<util_alias::Options>(path, diagnosticEngine_);
    if (!options_->Parse(ark::Span(&path, 1))) {
        return false;
    }
    if (metadataEnabled_) {
        options_->SetEmitMetadata(true);
    }
    ark::Logger::ComponentMask mask {};
    mask.set(ark::Logger::Component::ES2PANDA);
    ark::Logger::InitializeStdLogging(options_->LogLevel(), mask);

    fileName_ = fileName;
    source_ = src;
    input_ = std::make_unique<ark::es2panda::SourceFile>(fileName_, source_, options_->IsModule());
    auto *ctx = publicContext_.get();
    config_.options = options_.get();
    ctx->config = &config_;
    ctx->input = input_->source;
    ctx->sourceFileName = input_->filePath;
    ctx->sourceFile = input_.get();
    ctx->allocator = Allocator();
    ctx->diagnosticEngine = &diagnosticEngine_;
    phaseManager_ = std::make_unique<compiler_alias::PhaseManager>(ctx);
    ctx->phaseManager = phaseManager_.get();
    parser_ = std::make_unique<parser_alias::Parser>(ctx, parser_alias::ParserStatus::NO_OPTS);
    ctx->parser = parser_.get();
    ctx->SetChecker(Checker());
    emitter_ = std::make_unique<compiler_alias::Emitter>(ctx);
    ctx->emitter = emitter_.get();
    parser_->ParseGlobal();
    while (auto phase = phaseManager_->NextPhase()) {
        if (beforeCheck && phase->Name() == "CheckerPhase") {
            beforeCheck(ctx);
        }
        if (!phase->Apply(ctx)) {
            return false;
        }
        if (afterCheck && phase->Name() == "CheckerPhase") {
            afterCheck(ctx);
        }
    }
    return true;
}

std::unique_ptr<ark::pandasm::Program> CheckerTest::EmitProgram()
{
    publicContext_->codeGenCb = [](plib_alias::Context *ctx, varbinder_alias::FunctionScope *scope,
                                   compiler_alias::ProgramElement *element) {
        compiler_alias::RegSpiller regSpiller;
        auto allocator = ark::es2panda::ScopedAllocatorsManager::CreateAllocator();
        compiler_alias::AstCompiler astCompiler;
        compiler_alias::CodeGen cg(&allocator, &regSpiller, ctx, std::make_tuple(scope, element, &astCompiler));
        compiler_alias::FunctionEmitter(&cg, element).Generate();
    };
    compiler_alias::CompilerImpl compiler(options_->GetThread(), {});
    compiler.CompileFunctions(publicContext_.get());
    emitter_->EmitRecords();
    return std::unique_ptr<ark::pandasm::Program>(emitter_->DumpDebugInfo());
}

checker_alias::Type *CheckerTest::FindClassType(varbinder_alias::Binder *varbinder, std::string_view className)
{
    const auto &classDefs = varbinder->Program()->Records().ClassDefinitions();
    auto baseClass = std::find_if(classDefs.begin(), classDefs.end(), [className](ark::es2panda::ir::ClassDefinition *cdef) {
        return cdef->Ident()->Name().Is(className);
    });
    if (baseClass == classDefs.end()) {
        return nullptr;
    }
    return (*baseClass)->TsType();
}

checker_alias::Type *CheckerTest::FindTypeAlias(checker_alias::Checker *checker, std::string_view aliasName)
{
    auto *foundVar =
        checker->Scope()->FindLocal(aliasName, varbinder_alias::ResolveBindingOptions::TYPE_ALIASES);
    if (foundVar == nullptr) {
        return nullptr;
    }
    return foundVar->Declaration()->Node()->AsTSTypeAliasDeclaration()->TypeAnnotation()->TsType();
}

}  // namespace test::utils
