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

#include "checker/checker.h"
#include "checker/semanticAnalyzer.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/emitter.h"
#include "compiler/core/regSpiller.h"
#include "compiler/lowering/phase.h"
#include "ir/astNode.h"
#include "panda_executable_path_getter.h"
#include "parser/parser.h"
#include "util/diagnosticEngine.h"
#include "util/eheap.h"
#include "util/options.h"

#include <gtest/gtest.h>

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

    void SetDebugInfo(bool enabled)
    {
        options_->SetDebugInfo(enabled);
    }

    static void SetUpTestSuite();
    static void TearDownTestSuite();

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

    using CheckHook = std::function<void(plib_alias::Context *)>;

    bool CheckSource(std::string_view fileName, std::string_view src, const CheckHook &beforeCheck = {});

    void InitializeChecker(std::string_view fileName, std::string_view src, const CheckHook &afterCheck = {},
                           const CheckHook &beforeCheck = {})
    {
        ASSERT_TRUE(RunPhases(fileName, src, afterCheck, beforeCheck) || diagnosticEngine_.IsAnyError());
    }

    template <typename CustomFunc>
    std::unique_ptr<ark::pandasm::Program> RunCheckerWithCustomFunc(std::string_view fileName, std::string_view src,
                                                                    CustomFunc customFunc)
    {
        if (!RunPhases(fileName, src, {}, {})) {
            return nullptr;
        }
        Program()->Ast()->IterateRecursively(customFunc);
        return EmitProgram();
    }

    NO_COPY_SEMANTIC(CheckerTest);
    NO_MOVE_SEMANTIC(CheckerTest);

private:
    bool RunPhases(std::string_view fileName, std::string_view src, const CheckHook &afterCheck,
                   const CheckHook &beforeCheck);
    std::unique_ptr<ark::pandasm::Program> EmitProgram();

    ark::es2panda::EHeap::Scope eheapScope_;
    std::unique_ptr<ark::es2panda::ArenaAllocator> allocator_;
    std::unique_ptr<plib_alias::Context> publicContext_;
    std::unique_ptr<compiler_alias::PhaseManager> phaseManager_;
    std::string es2pandaPath_;
    util_alias::DiagnosticEngine diagnosticEngine_;
    checker_alias::Checker checker_;
    // Tests can request declarations after RunPhases has returned.
    std::string fileName_;
    std::string source_;
    std::unique_ptr<util_alias::Options> options_;
    std::unique_ptr<ark::es2panda::SourceFile> input_;
    std::unique_ptr<parser_alias::Parser> parser_;
    std::unique_ptr<compiler_alias::Emitter> emitter_;
    bool metadataEnabled_ = false;
};

}  // namespace test::utils

#endif  // ES2PANDA_TEST_UTILS_CHECKER_TEST_H
