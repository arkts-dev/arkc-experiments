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

#ifndef ES2PANDA_PARSER_INCLUDE_PROGRAM_H
#define ES2PANDA_PARSER_INCLUDE_PROGRAM_H

#include "ir/statements/blockStatement.h"
#include "lexer/token/sourceLocation.h"
#include "libarkbase/mem/pool_manager.h"
#include "libarkbase/os/filesystem.h"
#include "util/enumbitops.h"
#include "util/es2pandaMacros.h"
#include "util/importPathManager.h"
#include "util/path.h"
#include "util/ustring.h"
#include "varbinder/binder.h"
#include "varbinder/recordTable.h"

#include <memory>
#include <mutex>
#include <optional>
#include <unordered_map>

namespace ark::es2panda::ir {
class BlockStatement;
class ClassDefinition;
class ImportDeclaration;
class Module;
class Statement;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
class Binder;
class FunctionScope;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::lexer {
class Lexer;
}  // namespace ark::es2panda::lexer

namespace ark::es2panda::parser {

#ifndef NDEBUG
constexpr uint32_t POISON_VALUE {0x12346789};
#endif

template <util::ModuleKind KIND>
class ProgramAdapter;

template <util::ModuleKind... KINDS>
class ExternalDeclsImpl final {
public:
    template <util::ModuleKind KIND>
    using ProgramsSubmap = ArenaVector<ProgramAdapter<KIND> *>;
    using TransitiveExternals = std::tuple<ProgramsSubmap<KINDS>...>;

    explicit ExternalDeclsImpl() : transitiveExternals_(ProgramsSubmap<KINDS>()...) {}

    template <typename SubmapT>
    static constexpr auto GetModuleKindFromSubmapType()
    {
        using SubmapProgramT = std::remove_pointer_t<typename std::remove_reference_t<SubmapT>::value_type>;
        return SubmapProgramT::MODULE_KIND;
    }

    bool Empty() const
    {
        bool emptyTransitive = (std::get<ProgramsSubmap<KINDS>>(transitiveExternals_).empty() && ...);
        bool emptyDirect = direct_.empty();
        return emptyTransitive && emptyDirect;
    }

    template <util::ModuleKind KIND>
    const auto &Get() const
    {
        return std::get<ProgramsSubmap<KIND>>(transitiveExternals_);
    }

    template <util::ModuleKind KIND>
    auto &Get()
    {
        return std::get<ProgramsSubmap<KIND>>(transitiveExternals_);
    }

    template <typename ProgVisitor, util::ModuleKind SUBMAP_KIND>
    static constexpr bool INVOCABLE = std::is_invocable_v<ProgVisitor, ProgramAdapter<SUBMAP_KIND> *>;

    // Visits submaps selected by the following constraints:
    // - explicitly specified 'KINDS_TO_VISIT';
    // - callback parameter type;
    // - explicitly requested metadata-based programs to include
    //     can be included either by 'WITH_METADATA_PROGRAMS' flag or by mention in 'KINDS_TO_VISIT'
    template <bool WITH_METADATA_PROGRAMS = false,
              util::ModuleKind... KINDS_TO_VISIT, typename ProgramVisitor>
    void Visit(const ProgramVisitor &cb)
    {
        static_assert(((INVOCABLE<ProgramVisitor, KINDS>) || ...), "Visitor isn't invocable for any kind of programs");
        auto submapVisitor = [&cb](const auto &submap) {
            // CC-OFFNXT(G.NAM.03-CPP) project codestyle
            constexpr auto CUR_SUBMAP_KIND = GetModuleKindFromSubmapType<decltype(submap)>();
            for (auto *prog : submap) {
                ES2PANDA_ASSERT(prog->GetModuleKind() == CUR_SUBMAP_KIND);
                if constexpr (INVOCABLE<ProgramVisitor, CUR_SUBMAP_KIND>) {
                    // Invoke callback directly only if there are no metadata-based programs in the requested kinds,
                    // or only metadata-based programs are being handled (it happens to load metadata itself)
                    if constexpr (((sizeof...(KINDS_TO_VISIT) == 1) ||
                                   ((KINDS_TO_VISIT != util::ModuleKind::METADATA_DECL) || ...)) &&
                                  (sizeof...(KINDS_TO_VISIT) != 0)) {
                        cb(prog);
                        continue;
                    }
                    if (prog->IsMetadataLoadedIfApplicable()) {
                        cb(prog);
                    }
                }
            }
        };
        if constexpr (WITH_METADATA_PROGRAMS && ((KINDS_TO_VISIT != util::ModuleKind::METADATA_DECL) || ...)) {
            VisitSubmaps<KINDS_TO_VISIT..., util::ModuleKind::METADATA_DECL>(submapVisitor);
        } else {
            VisitSubmaps<KINDS_TO_VISIT...>(submapVisitor);
        }
    }

    void Add(Program *progToInsert);

    auto &Direct()
    {
        return direct_;
    }

    const auto &Direct() const
    {
        return direct_;
    }

private:
    template <util::ModuleKind... KINDS_TO_VISIT, typename SubmapVisitor>
    void VisitSubmaps(SubmapVisitor &cb)
    {
        if constexpr (sizeof...(KINDS_TO_VISIT) == 0) {
            ((cb(std::get<ProgramsSubmap<KINDS>>(transitiveExternals_))), ...);
        } else {
            ((cb(std::get<ProgramsSubmap<KINDS_TO_VISIT>>(transitiveExternals_))), ...);
        }
    }

private:
    TransitiveExternals transitiveExternals_;

    using DirectExternalPrograms = ArenaUnorderedMap<ArenaString, Program *>;
    DirectExternalPrograms direct_;

    friend Program;
};

// A compiled scope consists of independent, complete syntax units. The
// module's own syntax contains its imports and explicit export clauses.
struct CompiledDeclarations {
    struct Range {
        uint32_t start;
        uint32_t end;
        uint32_t firstChild;
        bool exported;
        bool record;
        bool defaultExport;
    };
    struct Request {
        ir::AstNode *source;
        Program *target;
    };
    std::unordered_multimap<std::string_view, Range> pending;
    std::vector<Request> requests;
    std::vector<ir::Module *> units;
};

struct ModuleExports {
    struct Alias {
        util::StringView local;
        const ir::AstNode *declaration;
        const ir::AstNode *importSpecifier {};
    };
    using Aliases = ArenaMap<util::StringView, Alias>;

    struct Named {
        // Clauses retain diagnostic order. Direct names are sorted for lookup
        // without resolving the variables behind the exports.
        ArenaVector<ir::Statement *> clauses;
        ArenaVector<util::StringView> direct;
    };

    Aliases aliases;
    util::StringView defaultName {};
    Named named;
    ArenaVector<ir::ImportDeclaration *> wildcards;
    ArenaVector<std::pair<ir::ClassDefinition *, Named>> namespaceExports;
};

class Program {
protected:
    Program(const util::ImportInfo &importInfo, ArenaAllocator *allocator, varbinder::Binder *varbinder);
    friend ArenaAllocator;

public:
    using ModuleKind = util::ModuleKind;

    using ExternalDecls = ExternalDeclsImpl<ModuleKind::MODULE, ModuleKind::SOURCE_DECL,
                                            ModuleKind::CACHE_DECL, ModuleKind::METADATA_DECL>;

    template <util::ModuleKind KIND = util::ModuleKind::MODULE>
    static ProgramAdapter<KIND> *New(const util::ImportInfo &importInfo, public_lib::Context *context);

    virtual ~Program();

    NO_COPY_SEMANTIC(Program);
    NO_MOVE_SEMANTIC(Program);

    ArenaAllocator *Allocator() const
    {
        return allocator_;
    }

    varbinder::RecordTable &Records()
    {
        return records_;
    }

    const varbinder::RecordTable &Records() const
    {
        return records_;
    }

    const ModuleExports &Exports() const
    {
        return exports_;
    }

    void SetExports(ModuleExports &&exports)
    {
        exports_ = std::move(exports);
    }

    void RecordNamespaceExports(ir::ClassDefinition *owner, ModuleExports::Named &&exports)
    {
        if (!exports.clauses.empty()) {
            exports_.namespaceExports.emplace_back(owner, std::move(exports));
        }
    }

    void SetBinder(varbinder::Binder *varbinder);

    const varbinder::Binder *Binder() const;

    varbinder::Binder *Binder();

    const util::ImportInfo &GetImportInfo() const
    {
        return importInfo_;
    }

    std::string_view SourceCode() const
    {
        return sourceCode_;
    }

    const lexer::LineIndex &GetLineIndex() const;

    void AddLineIndexUsage(util::MemoryUsage &usage) const
    {
        if (lineIndex_ != nullptr) {
            lineIndex_->AddMemoryUsage(usage);
        }
    }

    uint32_t SourceBase() const noexcept
    {
        return sourceBase_;
    }
    bool IsWarningSuppressed(size_t sourceIndex, uint32_t warningId) const;

    util::StringView SourceFilePath() const
    {
        return sourceFile_.GetPath();
    }

    const util::Path &SourceFile() const
    {
        return sourceFile_;
    }

    util::StringView FileName() const
    {
        return sourceFile_.GetFileName();
    }

    util::StringView FileNameWithExtension() const
    {
        return sourceFile_.GetFileNameWithExtension();
    }

    util::StringView AbsoluteName() const
    {
        return sourceFile_.GetAbsolutePath();
    }

    std::string RelativeFilePath(const public_lib::Context *context) const;

    std::optional<std::string> TryRelativeFilePathViaArkTsPaths(const public_lib::Context *context) const;

    std::string_view GetCachedRelativeFilePath(const public_lib::Context *context) const;

    ir::BlockStatement *Ast()
    {
        return ast_;
    }

    const ir::BlockStatement *Ast() const
    {
        return ast_;
    }

    void SetAst(ir::BlockStatement *ast)
    {
        ast_ = ast;
    }

    CompiledDeclarations *Declarations() const
    {
        return declarations_.get();
    }

    CompiledDeclarations &InitDeclarations()
    {
        ES2PANDA_ASSERT(declarations_ == nullptr);
        declarations_ = std::make_unique<CompiledDeclarations>();
        return *declarations_;
    }

    ir::ClassDefinition *GlobalClass();

    const ir::ClassDefinition *GlobalClass() const;

    void SetGlobalClass(ir::ClassDefinition *globalClass);

    ExternalDecls *GetExternalDecls()
    {
        return &externalDecls_;
    }

    const ExternalDecls *GetExternalDecls() const
    {
        return &externalDecls_;
    }

    void SetSource(const ark::es2panda::SourceFile &sourceFile)
    {
        sourceCode_ = sourceFile.source;
        sourceBase_ = EHeap::Sources().Register(this, sourceCode_.size());
        warningSuppressions_.clear();
        // ABC declarations have a diagnostic name inside the binary. Disk caches are real files.
        sourceFile_ = importInfo_.Kind() == util::ModuleKind::CACHE_DECL && importInfo_.IsCompiled()
                          ? util::Path::Virtual(sourceFile.filePath, Allocator())
                          : util::Path(sourceFile.filePath, Allocator());
        lineIndex_.reset();
        lineIndexInit_.emplace();
    }

    void AddModuleSource(Program *source)
    {
        ES2PANDA_ASSERT(HasModuleDeclaration() && !IsModulePart());
        source->moduleRoot_ = this;
        source->partIndex_ = moduleSources_.size();
        source->importInfo_.moduleName_ = ModuleName();
        moduleSources_.push_back(source);
    }

    const ArenaVector<Program *> &ModuleSources() const
    {
        return moduleSources_;
    }

    const Program *ModuleRoot() const
    {
        return moduleRoot_ != nullptr ? moduleRoot_ : this;
    }

    bool IsModulePart() const
    {
        return ModuleRoot() != this;
    }

    // The root body follows the listed parts, regardless of file discovery order.
    size_t ModuleBodyIndex() const
    {
        return IsModulePart() ? partIndex_ : moduleSources_.size();
    }

    void SetDeclaredModuleName(std::string_view name)
    {
        importInfo_.moduleName_ = name;
        moduleRoot_ = this;
    }

    bool HasModuleDeclaration() const
    {
        return moduleRoot_ != nullptr;
    }

    std::string_view ModuleName() const
    {
        return importInfo_.ModuleName();
    }

    virtual util::ModuleKind GetModuleKind() const = 0;

    template <util::ModuleKind KIND>
    bool Is() const
    {
        return GetModuleKind() == KIND;
    }

    template <util::ModuleKind KIND>
    ProgramAdapter<KIND> *As()
    {
        ES2PANDA_ASSERT(Is<KIND>());
        return static_cast<ProgramAdapter<KIND> *>(this);
    }

    bool IsDeclarationModule() const
    {
        return Is<util::ModuleKind::SOURCE_DECL>() || Is<util::ModuleKind::CACHE_DECL>();
    }

    void MarkASTAsLowered()
    {
        isASTlowered_ = true;
    }

    bool IsASTLowered() const
    {
        return isASTlowered_;
    }

    // Returns true if not applicable
    bool IsMetadataLoadedIfApplicable() const
    {
        return !Is<ModuleKind::METADATA_DECL>() || ast_ != nullptr;
    }

    bool IsBuiltSimultaneously() const;

    void SetIsBuiltSimultaneously(bool flag = true)
    {
        isBuiltSimultaneously_ = flag;
    }

    varbinder::ClassScope *GlobalClassScope();
    const varbinder::ClassScope *GlobalClassScope() const;

    varbinder::GlobalScope *GlobalScope();
    const varbinder::GlobalScope *GlobalScope() const;

    std::string Dump() const;

    void DumpSilent() const;

#ifndef NDEBUG
    bool IsDied() const
    {
        return poisonValue_ != POISON_VALUE;
    }
#endif

    void Clear();

private:
    void ResetAst()
    {
        ast_ = nullptr;
    }

    void RemoveASTLowered()
    {
        isASTlowered_ = false;
    }

    void SetExternalDecls(const ExternalDecls *externalDecls)
    {
        externalDecls_ = *externalDecls;
    }

private:
    public_lib::Context *const compilation_;
    util::ImportInfo importInfo_;
    ArenaAllocator *allocator_ {};
    ir::BlockStatement *ast_ {};
    std::unique_ptr<CompiledDeclarations> declarations_;
    util::Path sourceFile_;
    std::string_view sourceCode_ {};
    uint32_t sourceBase_ {};
    mutable std::unique_ptr<lexer::LineIndex> lineIndex_ {};
    mutable std::optional<std::once_flag> lineIndexInit_;
    friend class lexer::Lexer;
    friend class util::DiagnosticEngine;
    struct WarningSuppression {
        std::string_view name;
        std::optional<uint32_t> id;
    };
    struct LineWarningSuppression {
        size_t end;
        ArenaVector<WarningSuppression> warnings;
    };

    const WarningSuppression *FindWarningSuppression(size_t sourceIndex, uint32_t warningId) const;

    // Lexically derived source metadata, populated through the const parser
    // context. SetSource invalidates it; formatted AST fragments never publish it.
    mutable ArenaMap<size_t, LineWarningSuppression> warningSuppressions_ {};
    mutable ArenaString *cachedRelativePath_ {nullptr};

    bool isASTlowered_ {};
    bool isBuiltSimultaneously_ {false};

    // Additional files share this program's AST but retain their own source positions and suppressions.
    ArenaVector<Program *> moduleSources_ {allocator_->Adapter()};
    // Null for a source without a module header. Only the root owns an AST.
    const Program *moduleRoot_ {};
    size_t partIndex_ {};

    // NOTE(dkofanov): externalSources_ are stored only in main program. This field should be moved to
    // 'public_lib::Context'.
    ExternalDecls externalDecls_;

private:
    varbinder::Binder *binder_ {};
    ModuleExports exports_;
    varbinder::RecordTable records_ {allocator_};
#ifndef NDEBUG
    uint32_t poisonValue_ {POISON_VALUE};
#endif
};

template <util::ModuleKind KIND>
class ProgramAdapter final : public Program {
public:
    // CC-OFFNXT(G.NAM.03-CPP) project codestyle
    static constexpr auto MODULE_KIND = KIND;
    util::ModuleKind GetModuleKind() const override
    {
        return MODULE_KIND;
    }

    using Program::Program;
};

}  // namespace ark::es2panda::parser

#endif
