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

#include "compiler/base/literals.h"
#include "util/eheap.h"
#include "util/generatedNames.h"
#include "util/memoryUsage.h"
#include "util/nodeAllocator.h"

#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace ark::es2panda {
struct SourceFile;
class ProjectSources;
}
namespace ark::es2panda::parser {
class ImportCache;
struct ImportBuffer;
class Parser;
class Program;
}  // namespace ark::es2panda::parser
namespace ark::es2panda::plugin {
struct CallableKind;
}
namespace ark::es2panda::checker {
class Checker;
class ArrowType;
class GlobalTypeContext;
class ObjectType;
class MethodType;
}  // namespace ark::es2panda::checker
namespace ark::es2panda::varbinder {
class LocalVariable;
}
namespace ark::es2panda::tir {
struct Body;
struct EntryLayout;
struct Value;
}
namespace ark::es2panda::ir {
class AstNode;
class ClassDefinition;
class ScriptFunction;
}

namespace ark::es2panda::util {
class Options;
class DiagnosticEngine;
class OutputFiles;
class Plugin;
}  // namespace ark::es2panda::util

namespace ark::es2panda::compiler {
struct BodyTransforms;
struct ClosurePlan;
class PhaseManager;
class CompileQueue;
class Emitter;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::public_lib {

enum class Stage : uint8_t { INITIAL, PARSED, BINDING, CHECKED, LOWERING, FAILED };

using ComputedAbstracts =
    ArenaUnorderedMap<checker::ObjectType *,
                      std::pair<ArenaVector<checker::MethodType *>, ArenaUnorderedSet<checker::ObjectType *>>>;

struct Context final {
    Context();
    ~Context();
    NO_COPY_SEMANTIC(Context);
    NO_MOVE_SEMANTIC(Context);

    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    parser::ImportBuffer const *KeepImport(std::shared_ptr<parser::ImportBuffer const> buffer)
    {
        return importBuffers.emplace_back(std::move(buffer)).get();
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

    bool IsCompilationInput(const parser::Program *program) const;
    bool ShouldEmit(const ir::ScriptFunction *function) const;

    checker::Checker *CreateChecker();
    checker::Checker *GetChecker() const;

    void SetChecker(checker::Checker *checker)
    {
        checker_ = checker;
    }

    // Call only after all checking/codegen users have finished. Borrowed checkers
    // must not be used afterward; their input-view storage is released here.
    void ClearChecker();

    std::shared_ptr<parser::ImportCache> importCache;
    std::vector<std::shared_ptr<parser::ImportBuffer const>> importBuffers;
    std::vector<ArenaOwner<parser::Program>> programs;
    const util::Options *options = nullptr;

    std::string sourceFileName;
    std::string input;
    SourceFile const *sourceFile = nullptr;
    ArenaAllocator *allocator = nullptr;
    compiler::CompileQueue *queue = nullptr;
    std::vector<util::Plugin> const *plugins = nullptr;
    // Plugins register descriptors before binding. Imported and generated
    // headers can carry a resolved kind without spelling an annotation.
    std::vector<plugin::CallableKind const *> callableKinds;
    std::unordered_map<std::string, parser::Program *> pluginModules;
    std::unordered_map<ir::AstNode const *, plugin::CallableKind const *> declaredCallableKinds;
    std::shared_ptr<compiler::BodyTransforms const> bodyTransforms;
    std::vector<compiler::LiteralBuffer> contextLiterals;
    std::unordered_map<ir::ScriptFunction const *, tir::Body const *> bodies;
    util::MemoryUsage allocatedValues;
    // Only completed bodies contribute work to the allocation lowerings.
    std::vector<tir::Value const *> pendingLiterals;
    std::vector<compiler::ClosurePlan> pendingClosures;
    std::unordered_map<tir::Value const *, tir::Value const *> loweredAllocations;
    // A declaration and all of its applied calls share implicit parameter slots.
    std::unordered_map<ir::ScriptFunction const *, tir::EntryLayout const *> entryLayouts;
    // Source checking records completion facts for typed construction.
    // An unreachable exit is a body, finalizer, or entered return with
    // no normal continuation.
    std::unordered_set<ir::AstNode const *> unreachableStatements;
    std::unordered_set<ir::AstNode const *> unreachableExits;
    compiler::PhaseManager *phaseManager = nullptr;

    // NOTE(dkofanov)): The "main" program.
    // Keeps so called external sources.
    // Should be renamed or revised completely (taking into account "simultaneous" mode):
    ark::es2panda::parser::Program *parserProgram = nullptr;

    parser::Parser *parser = nullptr;
    compiler::Emitter *emitter = nullptr;

    util::DiagnosticEngine *diagnosticEngine = nullptr;
    util::OutputFiles *outputs = nullptr;
    Stage state = Stage::INITIAL;
    const ProjectSources *project = nullptr;
    std::vector<std::string> sourceFileNames;
    std::vector<uint8_t> metadata;
    std::unordered_map<ir::ClassDefinition const *, std::string> moduleDeclarations;
    // NOLINTEND(misc-non-private-member-variables-in-classes)

private:
    util::GeneratedNames names_;
    std::unique_ptr<checker::GlobalTypeContext> types_;
    // Destroy execution roots before the type views they borrow.
    std::unique_ptr<checker::Checker> ownedChecker_;
    checker::Checker *checker_ {};
};

}  // namespace ark::es2panda::public_lib

#endif
