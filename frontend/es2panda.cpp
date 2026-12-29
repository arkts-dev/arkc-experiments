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

#include "assembler/assembly-program.h"
#include "compiler/core/compilerImpl.h"
#include "es2panda.h"
#include "generated/diagnostic.h"
#include "public/public.h"
#include "util/diagnostic.h"
#include "util/eheap.h"
#include "util/generateBin.h"
#include "util/outputFiles.h"
#include "util/plugin.h"
#include "varbinder/binder.h"

namespace ark::es2panda {
constexpr size_t DEFAULT_THREAD_COUNT = 2;

namespace util {
class Options;
}  // namespace util

static std::string_view DirName(std::string_view const &path,
                                std::string_view const &delims = ark::os::file::File::GetPathDelim())
{
    std::size_t pos = path.find_last_of(delims);
    if (pos == std::string_view::npos) {
        return "./";
    }

    if (pos == 0) {
        return delims;
    }

    std::string_view dirPath = path.substr(0, pos);
    if (dirPath.compare(".") == 0 || dirPath.compare("..") == 0) {
        return path.substr(0, pos + 1);
    }

    return path.substr(0, pos);
}

SourceFile::SourceFile(std::string_view fn, std::string_view s) : filePath(fn), fileFolder(DirName(fn)), source(s) {}

SourceFile::SourceFile(std::string_view fn, std::string_view s, bool m)
    : filePath(fn), fileFolder(DirName(fn)), source(s), isModule(m)
{
}
SourceFile::SourceFile(std::string_view fn, std::string_view s, bool m, std::string_view d)
    : filePath(fn), fileFolder(DirName(fn)), source(s), isModule(m), dest(d)
{
}

SourceFile::SourceFile(std::string_view fn, std::string_view s, std::string_view rp, bool m)
    : filePath(fn), fileFolder(DirName(fn)), source(s), resolvedPath(DirName(rp)), isModule(m)
{
}

Compiler::Compiler() : Compiler(DEFAULT_THREAD_COUNT, {}) {}

Compiler::Compiler(size_t threadCount) : Compiler(threadCount, {}) {}

Compiler::Compiler(size_t threadCount, std::vector<util::Plugin> &&plugins)
    : plugins_(std::move(plugins)), compiler_(new compiler::CompilerImpl(threadCount, &plugins_))
{
}

Compiler::~Compiler()
{
    delete compiler_;
}

std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> Compiler::Compile(
    const SourceFile &input, const util::Options &options, util::DiagnosticEngine &diagnosticEngine,
    uint32_t parseStatus, const ProjectSources *project, util::OutputFiles *outputs)
{
    // A standalone API call owns its side files. The driver shares one set
    // across project inputs and publishes it only after ABC emission.
    util::OutputFiles localOutputs(diagnosticEngine);
    public_lib::Context context;
    context.outputs = outputs != nullptr ? outputs : &localOutputs;
    context.project = project;

    EHeap::Scope eHeapScope;
    auto allocator = EHeap::CreateAllocator();
    context.allocator = &allocator;

    try {
        auto programs = compiler_->Compile(
            compiler::CompilationUnit {input, options, parseStatus, diagnosticEngine}, &context);
        if (context.state == public_lib::Stage::FAILED && !diagnosticEngine.IsAnyError()) {
            diagnosticEngine.LogDiagnostic(diagnostic::COMPILE_FAILED,
                                           util::DiagnosticMessageParams {input.filePath, options.GetOutput()});
        }
        if (outputs == nullptr && !programs.empty() && !localOutputs.Publish()) {
            return {};
        }
        return programs;
    } catch (util::ThrowableDiagnostic &e) {
        diagnosticEngine.EnsureLocations();
        e.EnsureLocation();
        diagnosticEngine.InsertLog(std::make_shared<util::ThrowableDiagnostic>(e));
        return {};
    }
}

std::string Compiler::GetPhasesList() const
{
    return compiler::CompilerImpl::GetPhasesList();
}

void Compiler::DumpAsm(const pandasm::Program *prog)
{
    compiler::CompilerImpl::DumpAsm(prog);
}

// When compiling multi thread, this is need by each thread indenpengdentlt
util::DiagnosticEngine *g_diagnosticEngine = nullptr;
}  // namespace ark::es2panda
