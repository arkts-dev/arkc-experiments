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
#include "generated/diagnostic.h"
#include "public/es2panda_lib.h"
#include "util/generatedNames.h"
#include "util/nodeAllocator.h"

#include <list>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace ark::pandasm {
struct Program;
}
namespace ark::es2panda {
struct SourceFile;
class ProjectSources;
}
namespace ark::es2panda::parser {
class ImportCaches;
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
class Plugin;
}  // namespace ark::es2panda::util

namespace ark::es2panda::compiler {
struct BodyTransforms;
class PhaseManager;
class CompileQueue;
class Emitter;
}  // namespace ark::es2panda::compiler

namespace ark::es2panda::public_lib {

struct ConfigImpl final {
    ConfigImpl();
    std::shared_ptr<parser::ImportCaches> importCaches;
    const util::Options *options = nullptr;
    util::DiagnosticEngine *diagnosticEngine = nullptr;
    std::list<diagnostic::DiagnosticKind> diagnosticKindStorage;
};

using ComputedAbstracts =
    ArenaUnorderedMap<checker::ObjectType *,
                      std::pair<ArenaVector<checker::MethodType *>, ArenaUnorderedSet<checker::ObjectType *>>>;

struct Context final {
    Context();
    ~Context();
    NO_COPY_SEMANTIC(Context);
    NO_MOVE_SEMANTIC(Context);

    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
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

    // Retain imported buffers independently of the driver/configuration lifetime.
    std::shared_ptr<parser::ImportCaches> importCaches;
    ConfigImpl *config = nullptr;
    EHeap::Scope *eheapScope = nullptr;

    std::string sourceFileName;
    std::string input;
    SourceFile const *sourceFile = nullptr;
    ArenaAllocator *allocator = nullptr;
    compiler::CompileQueue *queue = nullptr;
    std::vector<util::Plugin> const *plugins = nullptr;
    bool validateParsedEdits = false;
    // Plugins register descriptors before binding. Imported and generated
    // headers can carry a resolved kind without spelling an annotation.
    std::vector<plugin::CallableKind const *> callableKinds;
    std::unordered_map<ir::AstNode const *, plugin::CallableKind const *> declaredCallableKinds;
    std::shared_ptr<compiler::BodyTransforms const> bodyTransforms;
    std::vector<compiler::LiteralBuffer> contextLiterals;
    std::unordered_map<ir::ScriptFunction const *, tir::Body const *> bodies;
    // Generated classes become available after checked body construction.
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

    // NOTE(mshimenkov): In case of using Emitter and building in simultaneous incremental mode
    // This map will contain more than one entry
    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> output = {};

    util::DiagnosticEngine *diagnosticEngine = nullptr;

    es2panda_ContextState state = ES2PANDA_STATE_NEW;
    std::string errorMessage;
    lexer::SourcePosition errorPos;

    bool lazyCheck = true;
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
