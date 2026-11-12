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

#ifndef ES2PANDA_PUBLIC_PUBLIC_H
#define ES2PANDA_PUBLIC_PUBLIC_H

#include <unordered_map>
#include "util/generatedNames.h"
#include "parser/program/ImportCache.h"
#include "public/es2panda_lib.h"

#include "assembler/assembly-program.h"
#include "libarkbase/mem/arena_allocator.h"

#include "parser/parser.h"
#include "parser/program/program.h"
#include "checker/checker.h"
#include "compiler/core/emitter.h"
#include "compiler/core/compileQueue.h"

namespace ark::es2panda::util {
class Options;
}  // namespace ark::es2panda::util

namespace ark::es2panda::compiler {
class PhaseManager;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::public_lib {

struct ConfigImpl final {
    std::shared_ptr<parser::ImportCaches> importCaches = std::make_shared<parser::ImportCaches>();
    const util::Options *options = nullptr;
    util::DiagnosticEngine *diagnosticEngine = nullptr;
    std::list<diagnostic::DiagnosticKind> diagnosticKindStorage;
};

using ComputedAbstracts =
    ArenaUnorderedMap<checker::ObjectType *,
                      std::pair<ArenaVector<checker::FunctionType *>, ArenaUnorderedSet<checker::ObjectType *>>>;

struct Context final {
    Context() = default;
    NO_COPY_SEMANTIC(Context);
    NO_MOVE_SEMANTIC(Context);

    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    using CodeGenCb =
        std::function<void(public_lib::Context *context, varbinder::FunctionScope *, compiler::ProgramElement *)>;

    parser::ImportCaches &Imports()
    {
        return *importCaches;
    }

    util::GeneratedNames &Names()
    {
        return names_;
    }

    ArenaAllocator *Allocator() const
    {
        return allocator;
    }

    template <typename T, typename... Args>
    T *AllocNode(Args &&...args)
    {
        return util::NodeAllocator::ForceSetParent<T>(Allocator(), std::forward<Args>(args)...);
    }

    checker::GlobalTypeContext &CreateTypeContext();
    checker::Checker *CreateChecker();
    checker::Checker *FindCheckerForTypes(checker::GlobalTypeContext *types) const;
    int32_t CurrentGeneration() const;
    checker::Checker *GetChecker() const;

    void PushChecker(checker::Checker *checker)
    {
        checkers_.push_back(checker);
    }

    // Call only after all checking/codegen users have finished. Borrowed checkers
    // must not be used afterward; their input-view storage is released here.
    void ClearCheckers();

    checker::SemanticAnalyzer *GetAnalyzer() const;

    void PushAnalyzer(checker::SemanticAnalyzer *analyzer)
    {
        return analyzers_.push_back(analyzer);
    }

    // NOTE(zhelyapov): It's calling side responsibility to release resources
    void ClearAnalyzers()
    {
        analyzers_.clear();
    }

    // Retain imported buffers independently of the driver/configuration lifetime.
    std::shared_ptr<parser::ImportCaches> importCaches = std::make_shared<parser::ImportCaches>();
    ConfigImpl *config = nullptr;
    EHeap::Scope *eheapScope = nullptr;

    std::string sourceFileName;
    std::string input;
    SourceFile const *sourceFile = nullptr;
    ArenaAllocator *allocator = nullptr;
    compiler::CompileQueue *queue = nullptr;
    std::vector<util::Plugin> const *plugins = nullptr;
    std::vector<compiler::LiteralBuffer> contextLiterals;
    CodeGenCb codeGenCb;
    compiler::PhaseManager *phaseManager = nullptr;

    // NOTE(dkofanov)): The "main" program.
    // Keeps so called external sources.
    // Should be renamed or revised completely (taking into account "simultaneous" mode):
    ark::es2panda::parser::Program *parserProgram = nullptr;

    parser::Parser *parser = nullptr;
    compiler::Emitter *emitter = nullptr;

    // NOTE(mshimenkov): In case of using Emitter and building in simultaneous incremental mode
    // This map will contain more than one entry
    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> output = {};

    util::DiagnosticEngine *diagnosticEngine = nullptr;

    es2panda_ContextState state = ES2PANDA_STATE_NEW;
    std::string errorMessage;
    lexer::SourcePosition errorPos;

    bool lazyCheck = true;
    std::vector<std::string> sourceFileNames;
    std::vector<uint8_t> metadata;
    // NOLINTEND(misc-non-private-member-variables-in-classes)

private:
    util::GeneratedNames names_;
    std::vector<std::unique_ptr<checker::GlobalTypeContext>> typeContexts_;
    // Destroy execution roots before the type views they borrow.
    std::vector<std::unique_ptr<checker::Checker>> ownedCheckers_;
    std::vector<checker::Checker *> checkers_;
    std::vector<checker::SemanticAnalyzer *> analyzers_;
};

}  // namespace ark::es2panda::public_lib

#endif
