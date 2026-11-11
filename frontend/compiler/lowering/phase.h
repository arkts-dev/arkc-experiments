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

#ifndef ES2PANDA_COMPILER_LOWERING_PHASE_H
#define ES2PANDA_COMPILER_LOWERING_PHASE_H

#include <type_traits>

#include "libarkbase/macros.h"
#include "parser/program/program.h"
#include "varbinder/ETSBinder.h"
#include "public/public.h"
#include "phase_id.h"

namespace ark::es2panda::compiler {

class Phase {
public:
    /* If Apply returns false, processing is stopped. */
    bool Apply(public_lib::Context *ctx);

    virtual ~Phase() = default;
    Phase() = default;

    NO_COPY_SEMANTIC(Phase);
    NO_MOVE_SEMANTIC(Phase);

    virtual std::string_view Name() const = 0;

    virtual void Setup() {}

    virtual bool Precondition()
    {
        return true;
    }

    virtual bool Perform() = 0;

    virtual bool Postcondition()
    {
        return true;
    }

protected:
    auto *Context() const
    {
        return ctx_;
    }

    auto *DE() const
    {
        return Context()->diagnosticEngine;
    }

    const auto *Options() const
    {
        return ctx_->config->options;
    }

private:
    friend class PhaseManager;
    public_lib::Context *ctx_ {nullptr};

    int32_t id_ {INVALID_PHASE_ID};
};

template <typename ProgramsSelector>
class PhaseForSelectedPrograms : public Phase {
    bool Precondition() override
    {
        return ProgramsSelector::Apply(Context(), [this](auto *prog) { return PreconditionForProgram(prog); });
    }

    bool Perform() final
    {
        return ProgramsSelector::Apply(Context(), [this](auto *prog) { return PerformForProgram(prog); });
    }

    bool Postcondition() override
    {
        return ProgramsSelector::Apply(Context(), [this](auto *prog) { return PostconditionForProgram(prog); });
    }

    virtual bool PreconditionForProgram([[maybe_unused]] const parser::Program *program)
    {
        return true;
    }

    virtual bool PerformForProgram(parser::Program *program) = 0;

    virtual bool PostconditionForProgram([[maybe_unused]] const parser::Program *program)
    {
        return true;
    }
};

// Traversal-only callbacks return void; phase callbacks must retain their failure result.
template <typename CB, typename Program>
static bool ApplyProgramCallback(const CB &cb, Program *program)
{
    if constexpr (std::is_void_v<decltype(cb(program))>) {
        cb(program);
        return true;
    } else {
        static_assert(std::is_same_v<decltype(cb(program)), bool>, "Program callbacks must return bool or void");
        return cb(program);
    }
}

template <util::ModuleKind... PROGRAM_KINDS_TO_VISIT>
struct ProgramsByKindSelector {
    template <typename CB>
    static bool Apply(public_lib::Context *context, const CB &cb)
    {
        bool result = true;

        // 1. external declarations:
        context->parserProgram->GetExternalDecls()->template Visit<true, false, PROGRAM_KINDS_TO_VISIT...>(
            [&cb, &result](auto *extProg) {
                bool precondition = extProg->IsASTLowered();
                if constexpr ((sizeof...(PROGRAM_KINDS_TO_VISIT) != 1) &&
                              ((PROGRAM_KINDS_TO_VISIT == util::ModuleKind::METADATA_DECL) || ...)) {
                    // Don't invoke callback for metadata-based programs if the metadata has not been loaded yet
                    // except the case when invoking callback for the metadata-based programs only, to load them.
                    precondition = precondition || !extProg->IsMetadataLoadedIfApplicable();
                }
                result &= precondition || ApplyProgramCallback(cb, extProg);
            });

        // 2. main program if match:
        if (((PROGRAM_KINDS_TO_VISIT == context->parserProgram->GetModuleKind()) || ...)) {
            result &= ApplyProgramCallback(cb, context->parserProgram);
        }

        return result;
    }
};

// A helper for phases relying on "stdlib" and "simultaneous" compilation modes
struct ProgramsToBeEmittedSelector {
    template <typename CB>
    static bool Apply(public_lib::Context *context, const CB &cb)
    {
        bool result = true;
        auto mode = context->config->options->GetCompilationMode();

        parser::Program *program = context->parserProgram;

        if (mode == CompilationMode::GEN_STD_LIB) {
            program->GetExternalDecls()->Visit([&cb, &result](auto *extProg) {
                if (extProg->IsASTLowered()) {
                    return;
                }
                result &= ApplyProgramCallback(cb, extProg);
            });
        } else if (mode == CompilationMode::SIMULTANEOUS) {
            program->GetExternalDecls()->Visit([&cb, &result](auto *extProg) {
                if (extProg->IsASTLowered() || !extProg->IsBuiltSimultaneously()) {
                    return;
                }
                result &= ApplyProgramCallback(cb, extProg);
            });
        } else if (mode == CompilationMode::SIMULTANEOUS_INCREMENTAL) {
            program->GetExternalDecls()->Visit([&cb, &result, context](auto *extProg) {
                if (extProg->IsASTLowered() || !extProg->IsBuiltSimultaneously()) {
                    return;
                }
                // NOTE(mshimenkov): Since some lowerings may create new class/interface decls and add them to the
                // program, the right program and corresponding data structures should be set
                auto *checker = context->GetChecker();
                auto *binder = context->parserProgram->VarBinder()->AsETSBinder();
                varbinder::RecordTableContext recordTableCtx(binder, extProg);
                if (binder->TopScope() == nullptr) {
                    // Phases before InitScopesPhase, there are no scopes yet
                    result &= ApplyProgramCallback(cb, extProg);
                } else {
                    checker::ScopeContext checkerScopeCtx(checker, extProg->GlobalScope());
                    varbinder::GlobalScopeContext binderScopeCtx(binder, extProg, extProg->GlobalScope());
                    varbinder::TopScopeContext binderTopScopeCtx(binder, extProg->GlobalScope());
                    result &= ApplyProgramCallback(cb, extProg);
                }
            });
        }

        result &= ApplyProgramCallback(cb, program);
        return result;
    }
};

// NOTE(dkofanov): 'PACKAGE' is to be removed.
using PhaseForSourcePrograms = PhaseForSelectedPrograms<
    ProgramsByKindSelector<util::ModuleKind::PACKAGE, util::ModuleKind::MODULE, util::ModuleKind::SOURCE_DECL>>;
using PhaseForAllPrograms = PhaseForSelectedPrograms<
    ProgramsByKindSelector<util::ModuleKind::PACKAGE, util::ModuleKind::MODULE, util::ModuleKind::SOURCE_DECL,
                           util::ModuleKind::ETSCACHE_DECL, util::ModuleKind::METADATA_DECL>>;

using PhaseForProgramsToBeEmitted = PhaseForSelectedPrograms<ProgramsToBeEmittedSelector>;

// NOTE(dkofanov): #32419.
// 'PhaseForProgramsWithBodies' is a replacement for 'PhaseForBodies'.
// It fact, 'PhaseForBodies' used to apply only to programs to be emitted, not to all the programs-with-bodies.
// While this behavior is incorrect and unexpected, 'PhaseForProgramsWithBodies_LEGACY' is introduced conservatively,
// which should be repalced with 'PhaseForProgramsWithBodies' or 'PhaseForProgramsToBeEmitted'.
// CC-OFFNXT(G.NAM.03-CPP) project codestyle
using PhaseForProgramsWithBodies_LEGACY = PhaseForProgramsToBeEmitted;  // NOLINT(readability-identifier-naming)
using PhaseForProgramsWithBodies =
    PhaseForSelectedPrograms<ProgramsByKindSelector<util::ModuleKind::PACKAGE, util::ModuleKind::MODULE>>;

using PhaseForMetadataBasedPrograms = PhaseForSelectedPrograms<ProgramsByKindSelector<util::ModuleKind::METADATA_DECL>>;

class PhaseManager {
public:
    PhaseManager(ScriptExtension ext, ArenaAllocator *allocator) : allocator_ {allocator}, ext_ {ext}
    {
        InitializePhases();
        Reset();
    }

    PhaseManager(public_lib::Context *context, ScriptExtension ext, ArenaAllocator *allocator)
        : PhaseManager(ext, allocator)
    {
        context_ = context;
    }

    NO_COPY_SEMANTIC(PhaseManager);
    NO_MOVE_SEMANTIC(PhaseManager);

    ~PhaseManager();

    public_lib::Context *Context()
    {
        return context_;
    }

    PhaseId PreviousPhaseId() const
    {
        return prev_;
    }

    PhaseId CurrentPhaseId() const
    {
        return curr_;
    }

    void SetCurrentPhaseId(int32_t phaseId)
    {
        if (phaseId == curr_.minor) {
            return;
        }
        prev_ = curr_;

        if (curr_.minor > phaseId) {
            curr_.major++;
        }
        curr_.minor = phaseId;
    }

    void SetCurrentPhaseIdWithoutReCheck(int32_t phaseId)
    {
        if (phaseId == curr_.minor) {
            return;
        }
        curr_.major = 0;
        prev_ = {0, INVALID_PHASE_ID};
        curr_.minor = phaseId;
    }

    ArenaAllocator *Allocator() const
    {
        return allocator_;
    }

    bool IsInitialized() const
    {
        return allocator_ != nullptr && ext_ != ScriptExtension::INVALID;
    }

    void Reset();

    Phase *NextPhase()
    {
        if (next_ < static_cast<int32_t>(phases_.size())) {
            return phases_[next_++];
        }
        return nullptr;
    }

    Phase *CurrentPhase()
    {
        if (next_ > 0 && next_ <= static_cast<int32_t>(phases_.size())) {
            return phases_[next_ - 1];
        }
        return nullptr;
    }

    std::vector<Phase *> AllPhases();
    std::vector<Phase *> RebindPhases();
    std::vector<Phase *> RecheckPhases();

    void SetCurrentPhaseIdToAfterParse()
    {
        GetPhaseManager()->SetCurrentPhaseId(jsPluginAfterParse_);
    }

    void SetCurrentPhaseIdToAfterBind()
    {
        GetPhaseManager()->SetCurrentPhaseId(jsPluginAfterBind_);
    }

    void SetCurrentPhaseIdToAfterCheck()
    {
        GetPhaseManager()->SetCurrentPhaseId(jsPluginAfterCheck_);
    }

    void SetCurrentPhaseIdToAfterLower()
    {
        GetPhaseManager()->SetCurrentPhaseId(jsPluginAfterLower_);
    }

    int32_t GetCurrentMajor() const;
    int32_t GetCurrentMinor() const;

    std::vector<Phase *> GetSubPhases(const std::vector<std::string_view> &phaseNames);

private:
    void InitializePhases();
    PhaseId prev_ {0, INVALID_PHASE_ID};
    PhaseId curr_ {0, INVALID_PHASE_ID};
    int32_t next_ {INVALID_PHASE_ID};
    int32_t jsPluginAfterParse_ {0};
    int32_t jsPluginAfterBind_ {0};
    int32_t jsPluginAfterCheck_ {0};
    int32_t jsPluginAfterLower_ {0};

    ArenaAllocator *allocator_ {nullptr};
    public_lib::Context *context_ {nullptr};
    ScriptExtension ext_ {ScriptExtension::INVALID};
    std::vector<Phase *> phases_;
};

}  // namespace ark::es2panda::compiler

#endif
