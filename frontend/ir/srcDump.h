/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd. All rights reserved.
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

#ifndef ES2PANDA_IR_SRCDUMP_H
#define ES2PANDA_IR_SRCDUMP_H

#include "ir/astNode.h"

#include <unordered_set>

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::parser {
class Program;
}

namespace ark::es2panda::ir {

// Forward declarations
class ClassDefinition;
class TSTypeAliasDeclaration;
class ClassProperty;
class TSInterfaceDeclaration;
class TSEnumDeclaration;

class SrcDumper;

struct DeclarationRange {
    std::string name;
    uint32_t start;
    uint32_t end;
    bool exported;
    bool record;
    bool defaultExport;
};

class Declgen final {
public:
    using NodeVariant =
        std::variant<std::monostate, const ark::es2panda::ir::ClassDefinition *,
                     const ark::es2panda::ir::TSTypeAliasDeclaration *, const ark::es2panda::ir::ClassProperty *,
                     const ark::es2panda::ir::TSInterfaceDeclaration *, const ark::es2panda::ir::TSEnumDeclaration *>;

    explicit Declgen(public_lib::Context *ctx) : ctx_ {ctx} {}

    void Reference(SrcDumper *dumper, const Identifier *use);

    void Dump(SrcDumper *dumper, const checker::Type *type, const AstNode *site);

    void CollectImport(const ir::ImportDeclaration *import);

    class Lock final {
    private:
        class Releaser final {
        public:
            NO_COPY_SEMANTIC(Releaser);
            Releaser &operator=(Releaser &&other) = delete;
            Releaser(Releaser &&other) : lock_ {other.lock_}, prevAcquired_ {other.prevAcquired_}
            {
                other.lock_ = nullptr;
            }

            Releaser() : lock_ {nullptr}, prevAcquired_ {false} {}
            explicit Releaser(Lock *lock) : lock_ {lock}, prevAcquired_ {lock->acquired_}
            {
                if (lock_ != nullptr) {
                    lock_->releasers_++;
                }
            }

            ~Releaser()
            {
                if (lock_ != nullptr) {
                    lock_->acquired_ = prevAcquired_;
                    lock_->releasers_--;
                }
            }

        private:
            Lock *lock_;
            bool prevAcquired_;
        };

    public:
        void Acquire()
        {
            ES2PANDA_ASSERT(releasers_ != 0);
            acquired_ = true;
        }

        bool IsAcquired()
        {
            return acquired_;
        }

        [[nodiscard]] auto BuildReleaser()
        {
            return Releaser {this};
        }

        [[nodiscard]] static auto BuildEmptyReleaser()
        {
            return Releaser {};
        }

    private:
        bool acquired_ {false};
        size_t releasers_ {};
    };

    std::string Header(const parser::Program &program) const;

    // Postdump
    auto BuildPostDumpIndirectDepsPhaseLockGuard()
    {
        return postDumpIndirectDepsPhaseLock_.BuildReleaser();
    }

    void SetPostDumpIndirectDepsPhase()
    {
        postDumpIndirectDepsPhaseLock_.Acquire();
    }

    bool IsPostDumpIndirectDepsPhase()
    {
        return postDumpIndirectDepsPhaseLock_.IsAcquired();
    }

    template <typename T>
    void AddNode(const std::string &key, T *value)
    {
        unExportNode_[key] = NodeVariant(value);
    }

    template <typename T>
    void PushTask(T &&task)
    {
        taskQueue_.emplace(std::forward<T>(task));
    }

    void Run();

private:
    std::string TypeName(SrcDumper *dumper, const AstNode *site, const AstNode *decl, std::string_view name);

    public_lib::Context *ctx_;

    /* "pre-dump": */
    void DumpNode(SrcDumper *dumper, const std::string &key);
    std::vector<const ir::ImportDeclaration *> imports_;
    std::unordered_set<std::string> referencedNames_;
    std::unordered_set<const ImportDeclaration *> referencedModules_;

    /* "post-dump": */
    Lock postDumpIndirectDepsPhaseLock_;
    // queued nodes that need to be post-dumped:
    std::queue<std::function<void()>> taskQueue_ {};
    // a dictionary with "hidden" nodes that may be dumped at post-dump.
    // NOTE(dkofanov): it should be aware of names collision, 'string' is to be changed to 'Variable *'.
    std::unordered_map<std::string, NodeVariant> unExportNode_ {};
};

class SrcDumper final {
public:
    static std::string DumpEtsSrc(const AstNode *classInstance);
    explicit SrcDumper(Declgen *dg = nullptr);

    void Add(std::string_view str);
    void Add(char ch);
    void Add(int8_t i);
    void Add(int16_t i);
    void Add(int32_t i);
    void Add(int64_t l);
    void Add(float f);
    void Add(double d);

    std::string Str() const;

    void IncrIndent();
    void DecrIndent();
    void Endl(size_t num = 1);

    bool IsDeclgen() const;
    Declgen *GetDeclgen() const;

    void DumpExports(parser::Program &program);
    void DumpDeclaration(const AstNode *node);
    std::string FinishDeclarations(std::string header, std::vector<DeclarationRange> &ranges);

    void SetDefaultExport() noexcept;
    [[nodiscard]] bool HasDefaultExport() const noexcept;

private:
    std::stringstream ss_;
    std::vector<DeclarationRange> declarations_;
    std::string indent_;

    /* declgen-specific: */
    Declgen *dg_;

    // Flag to avoid duplicate default export declarations
    bool hasDefaultExport_ = false;
};

}  // namespace ark::es2panda::ir

#endif  // ES2PANDA_IR_SRCDUMP_H
