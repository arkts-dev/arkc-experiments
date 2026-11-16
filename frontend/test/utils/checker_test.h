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

#ifndef ES2PANDA_TEST_UTILS_CHECKER_TEST_H
#define ES2PANDA_TEST_UTILS_CHECKER_TEST_H

#include "compiler/core/compilerImpl.h"
#include "compiler/lowering/phase.h"
#include "panda_executable_path_getter.h"
#include "compiler/core/regSpiller.h"
#include "compiler/core/astCompiler.h"
#include "compiler/core/emitter.h"
#include "compiler/core/codeGen.h"
#include "checker/semanticAnalyzer.h"
#include "ir/astNode.h"
#include "util/eheap.h"
#include "util/options.h"
#include "util/diagnosticEngine.h"
#include <gtest/gtest.h>

namespace ir_alias = ark::es2panda::ir;
namespace checker_alias = ark::es2panda::checker;
namespace varbinder_alias = ark::es2panda::varbinder;
namespace plib_alias = ark::es2panda::public_lib;
namespace parser_alias = ark::es2panda::parser;
namespace compiler_alias = ark::es2panda::compiler;
namespace util_alias = ark::es2panda::util;
namespace test::utils {

class CheckerTest : public testing::Test {
public:
    CheckerTest()
        : allocator_(ark::es2panda::EHeap::NewAllocator()),
          publicContext_ {std::make_unique<plib_alias::Context>()},
          es2pandaPath_ {PandaExecutablePathGetter::Get()[0]},
          checker_(allocator_.get(), diagnosticEngine_)
    {
    }

    ~CheckerTest() override = default;

    void EnableMetadataEmitting()
    {
        metadataEnabled_ = true;
    }

    static void SetUpTestCase()
    {
        ark::es2panda::ScopedAllocatorsManager::Initialize();
    }

    checker_alias::Checker *Checker()
    {
        return &checker_;
    }

    ark::es2panda::ArenaAllocator *Allocator()
    {
        return allocator_.get();
    }

    void SetWorkingDir(const std::string &dir)
    {
        es2pandaPath_ = dir;
    }

    const ark::es2panda::util::DiagnosticBase &GetAnyError() const
    {
        return diagnosticEngine_.GetAnyError();
    }

    parser_alias::Program *Program()
    {
        return publicContext_->parserProgram;
    }
    checker_alias::Type *FindClassType(varbinder_alias::Binder *varbinder, std::string_view className);

    checker_alias::Type *FindTypeAlias(checker_alias::Checker *checker, std::string_view aliasName);

    void InitializeChecker(std::string_view fileName, std::string_view src,
                           const std::function<void(plib_alias::Context *)> &afterCheck = {},
                           const std::function<void(plib_alias::Context *)> &beforeCheck = {})
    {
        auto es2pandaPathPtr = es2pandaPath_.c_str();
        ASSERT(es2pandaPathPtr);

        InitializeChecker<parser_alias::Parser, varbinder_alias::Binder, checker_alias::Checker,
                          compiler_alias::AstCompiler, compiler_alias::CodeGen, compiler_alias::RegSpiller,
                          compiler_alias::FunctionEmitter, compiler_alias::Emitter>(&es2pandaPathPtr, fileName, src,
                                                                                    &checker_, afterCheck, beforeCheck);
    }

    template <typename CustomFunc>
    std::unique_ptr<ark::pandasm::Program> RunCheckerWithCustomFunc(std::string_view fileName, std::string_view src,
                                                                    CustomFunc customFunc)
    {
        auto es2pandaPathPtr = es2pandaPath_.c_str();
        ASSERT(es2pandaPathPtr);

        return std::unique_ptr<ark::pandasm::Program>(
            InitializeCheckerWithCustomFunc<parser_alias::Parser, varbinder_alias::Binder, checker_alias::Checker,
                                            compiler_alias::AstCompiler,
                                            compiler_alias::CodeGen, compiler_alias::RegSpiller,
                                            compiler_alias::FunctionEmitter, compiler_alias::Emitter, CustomFunc>(
                &es2pandaPathPtr, fileName, src, &checker_, customFunc));
    }

    template <typename CodeGen, typename RegSpiller, typename FunctionEmitter, typename Emitter, typename AstCompiler>
    static plib_alias::Context::CodeGenCb MakeCompileJob()
    {
        return [](plib_alias::Context *context, varbinder_alias::FunctionScope *scope,
                  compiler_alias::ProgramElement *programElement) -> void {
            RegSpiller regSpiller;
            auto allocator = ark::es2panda::ScopedAllocatorsManager::CreateAllocator();
            AstCompiler astcompiler;
            CodeGen cg(&allocator, &regSpiller, context, std::make_tuple(scope, programElement, &astcompiler));
            FunctionEmitter funcEmitter(&cg, programElement);
            funcEmitter.Generate();
        };
    }

    template <typename Parser, typename Binder, typename Checker, typename AstCompiler, typename CodeGen,
              typename RegSpiller, typename FunctionEmitter, typename Emitter>
    void InitializeChecker(char const *const *argv, std::string_view fileName, std::string_view src,
                           checker_alias::Checker *checker,
                           const std::function<void(plib_alias::Context *)> &afterCheck,
                           const std::function<void(plib_alias::Context *)> &beforeCheck)
    {
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        auto options = std::make_unique<util_alias::Options>(argv[0], diagnosticEngine_);
        if (!options->Parse(ark::Span(argv, 1))) {
            return;
        }

        ark::Logger::ComponentMask mask {};
        mask.set(ark::Logger::Component::ES2PANDA);
        ark::Logger::InitializeStdLogging(options->LogLevel(), mask);

        ark::es2panda::Compiler compiler(options->GetThread());
        ark::es2panda::SourceFile input(fileName, src, options->IsModule());
        compiler_alias::CompilationUnit unit {input, *options, 0, diagnosticEngine_};

        auto config = plib_alias::ConfigImpl {};
        publicContext_->config = &config;
        publicContext_->config->options = &unit.options;
        publicContext_->input = unit.input.source;
        publicContext_->sourceFileName = unit.input.filePath;
        publicContext_->sourceFile = &unit.input;
        publicContext_->allocator = allocator_.get();

        phaseManager_ = std::make_unique<compiler_alias::PhaseManager>(publicContext_.get(), allocator_.get());
        publicContext_->phaseManager = phaseManager_.get();

        auto parser = Parser(publicContext_.get(), static_cast<parser_alias::ParserStatus>(unit.rawParserStatus));
        publicContext_->parser = &parser;

        publicContext_->PushChecker(checker);

        auto emitter = Emitter(publicContext_.get());
        publicContext_->emitter = &emitter;
        publicContext_->diagnosticEngine = &diagnosticEngine_;

        parser.ParseGlobal();
        while (auto phase = publicContext_->phaseManager->NextPhase()) {
            if (beforeCheck && phase->Name() == "CheckerPhase") {
                beforeCheck(publicContext_.get());
            }
            if (!phase->Apply(publicContext_.get())) {
                return;
            }
            if (afterCheck && phase->Name() == "CheckerPhase") {
                afterCheck(publicContext_.get());
            }
        }
    }

    template <typename Parser, typename Binder, typename Checker, typename AstCompiler,
              typename CodeGen, typename RegSpiller, typename FunctionEmitter, typename Emitter, typename CustomFunc>
    ark::pandasm::Program *InitializeCheckerWithCustomFunc(char const *const *argv, std::string_view fileName,
                                                           std::string_view src, checker_alias::Checker *checker,
                                                           CustomFunc customFunc)
    {
        // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
        auto options = std::make_unique<util_alias::Options>(argv[0], diagnosticEngine_);
        if (!options->Parse(ark::Span(argv, 1))) {
            return nullptr;
        }

        if (metadataEnabled_) {
            options->SetEmitMetadata(true);
        }

        ark::Logger::ComponentMask mask {};
        mask.set(ark::Logger::Component::ES2PANDA);
        ark::Logger::InitializeStdLogging(options->LogLevel(), mask);

        ark::es2panda::Compiler compiler(options->GetThread());
        ark::es2panda::SourceFile input(fileName, src, options->IsModule());
        compiler_alias::CompilationUnit unit {input, *options, 0, diagnosticEngine_};

        auto config = plib_alias::ConfigImpl {};
        publicContext_->config = &config;
        publicContext_->config->options = &unit.options;
        publicContext_->input = unit.input.source;
        publicContext_->sourceFileName = unit.input.filePath;
        publicContext_->sourceFile = &unit.input;
        publicContext_->allocator = allocator_.get();

        phaseManager_ = std::make_unique<compiler_alias::PhaseManager>(publicContext_.get(), allocator_.get());
        publicContext_->phaseManager = phaseManager_.get();

        auto parser = Parser(publicContext_.get(), static_cast<parser_alias::ParserStatus>(unit.rawParserStatus));
        publicContext_->parser = &parser;

        publicContext_->PushChecker(checker);

        auto emitter = Emitter(publicContext_.get());
        publicContext_->emitter = &emitter;
        publicContext_->diagnosticEngine = &diagnosticEngine_;

        parser.ParseGlobal();
        while (auto phase = publicContext_->phaseManager->NextPhase()) {
            if (!phase->Apply(publicContext_.get())) {
                return nullptr;
            }
        }

        // Run custom logic in here to modify ast
        Program()->Ast()->IterateRecursively(customFunc);

        publicContext_->codeGenCb = MakeCompileJob<CodeGen, RegSpiller, FunctionEmitter, Emitter, AstCompiler>();
        ark::es2panda::compiler::CompilerImpl compilerImpl(options->GetThread(), {});

        compilerImpl.CompileFunctions(publicContext_.get());
        publicContext_->emitter->EmitRecords();
        return publicContext_->emitter->DumpDebugInfo();
    }
    NO_COPY_SEMANTIC(CheckerTest);
    NO_MOVE_SEMANTIC(CheckerTest);

private:
    ark::es2panda::EHeap::Scope eheapScope_;
    std::unique_ptr<ark::es2panda::ArenaAllocator> allocator_;
    std::unique_ptr<plib_alias::Context> publicContext_;
    std::unique_ptr<compiler_alias::PhaseManager> phaseManager_;
    std::string es2pandaPath_;
    util_alias::DiagnosticEngine diagnosticEngine_;
    checker_alias::Checker checker_;
    bool metadataEnabled_ = false;
};

}  // namespace test::utils

#endif  // ES2PANDA_TEST_UTILS_CHECKER_TEST_H
