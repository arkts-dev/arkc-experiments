/*
 * Copyright (c) 2023-2025 Huawei Device Co., Ltd.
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

#include "optimize_bytecode.h"

#include "assembler/assembly-emitter.h"
#include "assembler/extensions/extensions.h"
#include "libarkfile/bytecode_instruction.h"
#include "bytecodeopt_options.h"
#include "bytecodeopt_peepholes.h"
#include "call_devirtualization.h"
#include "canonicalization.h"
#include "check_resolver.h"
#include "codegen.h"
#include "common.h"
#include "program_adapter.h"
#include "const_array_resolver.h"
#include "compiler/optimizer/ir/constants.h"
#include "compiler/optimizer/ir_builder/ir_builder.h"
#include "compiler/optimizer/ir_builder/pbc_iterator.h"
#include "compiler/optimizer/optimizations/branch_elimination.h"
#include "compiler/optimizer/optimizations/code_sink.h"
#include "compiler/optimizer/optimizations/cse.h"
#include "compiler/optimizer/optimizations/cleanup.h"
#include "compiler/optimizer/optimizations/if_merging.h"
#include "compiler/optimizer/optimizations/licm.h"
#include "compiler/optimizer/optimizations/lowering.h"
#include "compiler/optimizer/optimizations/lse.h"
#include "compiler/optimizer/optimizations/move_constants.h"
#include "compiler/optimizer/optimizations/peepholes.h"
#include "compiler/optimizer/optimizations/regalloc/reg_alloc.h"
#include "compiler/optimizer/optimizations/simplify_string_builder.h"
#include "compiler/optimizer/optimizations/vn.h"
#include "compiler/optimizer/pass_manager.h"
#include "libarkbase/mem/arena_allocator.h"
#include "libarkbase/mem/pool_manager.h"
#include "libarkfile/class_data_accessor.h"
#include "libarkfile/class_data_accessor-inl.h"
#include "libarkfile/method_data_accessor.h"
#include "reg_acc_alloc.h"
#include "reg_encoder.h"

#include "generated/runtime_adapter_inc.h"

#include <algorithm>
#include <atomic>
#include <pthread.h>
#include <regex>
#include <thread>

namespace ark::bytecodeopt {
// NOLINTNEXTLINE(fuchsia-statically-constructed-objects)
ark::bytecodeopt::Options g_options("");

template <typename T>
static void RunOpt(compiler::Graph *graph, [[maybe_unused]] BytecodeOptIrInterface *iface)
{
#ifndef NDEBUG
    // NOLINTNEXTLINE(readability-braces-around-statements, bugprone-suspicious-semicolon)
    if constexpr (std::is_same_v<T, compiler::Lowering>) {
        graph->SetLowLevelInstructionsEnabled();
    }
#endif  // NDEBUG
        // NOLINTNEXTLINE(readability-braces-around-statements, readability-misleading-indentation)
    if constexpr (std::is_same_v<T, ConstArrayResolver>) {
        graph->RunPass<ConstArrayResolver>(iface);
        // NOLINTNEXTLINE(readability-misleading-indentation)
    } else if constexpr (std::is_same_v<T, compiler::SimplifyStringBuilder>) {
        if (NeedToRunSimplifyStringBuilder(graph->GetLanguage())) {
            graph->RunPass<compiler::SimplifyStringBuilder>();
        }  // else skip pass
    } else {
        graph->RunPass<T>();
    }
}

template <typename... Passes>
static void RunOpts(compiler::Graph *graph, BytecodeOptIrInterface *iface = nullptr)
{
    ((graph->RunPass<compiler::Cleanup>(false), RunOpt<Passes>(graph, iface)), ...);
}

static void RunStaticO1(compiler::Graph *graph)
{
    // The bytecode adapters cannot resolve runtime classes for instanceof or recognize boxed classes.
    graph->RunPass<compiler::Peepholes>(compiler::Peepholes::ObjectTypes::SKIP);

    // Clean up after passes that can orphan instructions. Swapping inputs,
    // moving constants and assigning registers preserve def-use edges.
    graph->RunPass<compiler::Cleanup>(true);
    graph->RunPass<Canonicalization>();
    RunOpt<compiler::Lowering>(graph, nullptr);
    graph->RunPass<compiler::Cleanup>(true);
    graph->RunPass<compiler::MoveConstants>();
    graph->RunPass<BytecodeOptPeepholes>();
}

bool RunOptimizations(compiler::Graph *graph, BytecodeOptIrInterface *iface)
{
    constexpr int OPT_LEVEL_0 = 0;
    constexpr int OPT_LEVEL_1 = 1;
    constexpr int OPT_LEVEL_2 = 2;

    const auto level = g_options.GetOptLevel();
    if (level == OPT_LEVEL_0) {
        return false;
    }

    graph->RunPass<CheckResolver>();
    graph->RunPass<compiler::Cleanup>(false);
    // Resolve dependent phis once before O1. Later passes still need DCE and block cleanup.
    const bool staticO1 = !graph->IsDynamicMethod() && level == OPT_LEVEL_1;
    if (graph->IsDynamicMethod()) {
        RunOpts<compiler::ValNum, compiler::Lowering, compiler::MoveConstants>(graph);
    } else if (staticO1) {
        RunStaticO1(graph);
    } else if (level == OPT_LEVEL_2) {
        RunOpts<ConstArrayResolver, compiler::BranchElimination, compiler::SimplifyStringBuilder, compiler::ValNum,
                compiler::IfMerging, compiler::Cse, compiler::Peepholes, CallDevirtualization, compiler::Licm,
                compiler::Lse, compiler::ValNum, compiler::Cse, compiler::BranchElimination, Canonicalization,
                compiler::Lowering, compiler::MoveConstants, BytecodeOptPeepholes>(graph, iface);
    } else {
        UNREACHABLE();
    }

    graph->RunPass<compiler::Cleanup>(staticO1);
    graph->RunPass<RegAccAlloc>();

    if (!staticO1) {
        graph->RunPass<compiler::Cleanup>(false);
    }
    if (!RegAlloc(graph)) {
        LOG(ERROR, BYTECODE_OPTIMIZER) << "Failed compiler::RegAlloc";
        return false;
    }

    if (!graph->RunPass<RegEncoder>()) {
        LOG(ERROR, BYTECODE_OPTIMIZER) << "Failed RegEncoder";
        return false;
    }

    return true;
}

void BuildMapFromPcToIns(pandasm::Function &function, BytecodeOptIrInterface &irInterface, const compiler::Graph *graph,
                         compiler::RuntimeInterface::MethodPtr methodPtr)
{
    auto *pcInsMap = irInterface.GetPcInsMap();
    pcInsMap->reserve(function.ins.size());
    auto instructionsBuf = graph->GetRuntime()->GetMethodCode(methodPtr);
    compiler::BytecodeInstructions instructions(instructionsBuf, graph->GetRuntime()->GetMethodCodeSize(methodPtr));
    size_t idx = 0;
    for (auto insn : instructions) {
        pandasm::Ins &ins = function.ins[idx++];
        pcInsMap->emplace(instructions.GetPc(insn), &ins);
        if (idx >= function.ins.size()) {
            break;
        }
    }
}

static void ColumnNumberPropagate(pandasm::Function *function)
{
    auto &insVec = function->ins;
    uint32_t cn = compiler::INVALID_COLUMN_NUM;
    // handle the instructions that are at the beginning of code but do not have column number
    size_t k = 0;
    while (k < insVec.size() && cn == compiler::INVALID_COLUMN_NUM) {
        cn = insVec[k++].insDebug.ColumnNumber();
    }
    if (cn == compiler::INVALID_COLUMN_NUM) {
        LOG(DEBUG, BYTECODE_OPTIMIZER) << "Failed ColumnNumberPropagate: All insts have invalid column number";
        return;
    }
    for (size_t j = 0; j < k - 1L; j++) {
        insVec[j].insDebug.SetColumnNumber(cn);
    }

    // handle other instructions that do not have column number
    for (; k < insVec.size(); k++) {
        if (insVec[k].insDebug.ColumnNumber() != compiler::INVALID_COLUMN_NUM) {
            cn = insVec[k].insDebug.ColumnNumber();
        } else {
            insVec[k].insDebug.SetColumnNumber(cn);
        }
    }
}

static void LineNumberPropagate(pandasm::Function *function)
{
    if (function == nullptr || function->ins.empty()) {
        return;
    }
    std::uint32_t ln = 0;
    auto &insVec = function->ins;

    // handle the instructions that are at the beginning of code but do not have line number
    size_t i = 0;
    while (i < insVec.size() && ln == 0U) {
        ln = insVec[i++].insDebug.LineNumber();
    }
    if (ln == 0U) {
        LOG(DEBUG, BYTECODE_OPTIMIZER) << "Failed LineNumberPropagate: All insts have invalid line number";
        return;
    }
    for (size_t j = 0; j < i - 1L; j++) {
        insVec[j].insDebug.SetLineNumber(ln);
    }

    // handle other instructions that do not have line number
    for (; i < insVec.size(); i++) {
        if (insVec[i].insDebug.LineNumber() != 0U) {
            ln = insVec[i].insDebug.LineNumber();
        } else {
            insVec[i].insDebug.SetLineNumber(ln);
        }
    }
}

static void DebugInfoPropagate(pandasm::Function &function, const compiler::Graph *graph,
                               BytecodeOptIrInterface &irInterface)
{
    LineNumberPropagate(&function);
    if (graph->IsDynamicMethod()) {
        ColumnNumberPropagate(&function);
        function.localVariableDebug.clear();
    } else {
        // Allocation invalidates local ranges. Parameters keep their ordinal
        // and start immediately after the new register frame.
        auto &vars = function.localVariableDebug;
        auto isLocal = [&function](const auto &v) { return v.reg < 0 || !function.IsParameter(v.reg); };
        vars.erase(std::remove_if(vars.begin(), vars.end(), isLocal), vars.end());
        for (auto &v : vars) {
            auto ordinal = static_cast<uint32_t>(v.reg) - function.regsNum;
            v.reg = static_cast<int32_t>(graph->GetStackSlotsCount() + ordinal);
            v.start = 0;
            v.length = static_cast<uint32_t>(function.ins.size());
        }
    }
    irInterface.ClearPcInsMap();
}

static bool SkipFunction(const pandasm::Function &function, const std::string &funcName)
{
    if (ark::bytecodeopt::g_options.WasSetMethodRegex()) {
        static std::regex rgx(ark::bytecodeopt::g_options.GetMethodRegex());
        if (!std::regex_match(funcName, rgx)) {
            LOG(INFO, BYTECODE_OPTIMIZER) << "Skip Function " << funcName << ":Function's name doesn't match regex";
            return true;
        }
    }

    if (ark::bytecodeopt::g_options.IsSkipMethodsWithEh() && !function.catchBlocks.empty()) {
        LOG(INFO, BYTECODE_OPTIMIZER) << "Was not optimized " << funcName << ":Function has catch blocks";
        return true;
    }

    if ((function.GetTotalRegs() + function.GetParamsNum()) > compiler::VIRTUAL_FRAME_SIZE) {
        LOG(WARNING, BYTECODE_OPTIMIZER) << "Unable to optimize " << funcName
                                         << ": Function frame size is larger than allowed one";
        return true;
    }
    return false;
}

static void SetCompilerOptions(bool isDynamic)
{
    compiler::g_options.SetCompilerUseSafepoint(false);
    compiler::g_options.SetCompilerSupportInitObjectInst(true);
    if (!compiler::g_options.WasSetCompilerMaxBytecodeSize()) {
        compiler::g_options.SetCompilerMaxBytecodeSize(~0U);
    }
    if (isDynamic) {
        ark::bytecodeopt::g_options.SetSkipMethodsWithEh(true);
    }
}

struct MethodArenas {
    ArenaAllocator graph {SpaceType::SPACE_TYPE_COMPILER};
    ArenaAllocator scratch {SpaceType::SPACE_TYPE_COMPILER, nullptr, true};
};

static bool OptimizeGraph(compiler::Graph *graph, pandasm::Function &function, const std::string &funcName,
                          BytecodeOptIrInterface &irInterface,
                          const compiler::IrBuilder::ExceptionTable *exceptions = nullptr)
{
    LOG(INFO, BYTECODE_OPTIMIZER) << "Optimizing function: " << funcName;
    irInterface.ClearPcInsMap();
    BuildMapFromPcToIns(function, irInterface, graph, graph->GetMethod());
    bool built = exceptions != nullptr ? graph->RunPass<compiler::IrBuilder>(*exceptions)
                                       : graph->RunPass<compiler::IrBuilder>();
    if (!built) {
        LOG(WARNING, BYTECODE_OPTIMIZER) << "Optimizing " << funcName << ": IR builder failed!";
        return false;
    }

    if (graph->HasIrreducibleLoop()) {
        // RegAlloc doesn't play well with such graphs
        LOG(WARNING, BYTECODE_OPTIMIZER) << "Optimizing " << funcName << ": Graph has irreducible loop!";
        return false;
    }

    if (!RunOptimizations(graph, &irInterface)) {
        LOG(ERROR, BYTECODE_OPTIMIZER) << "Optimizing " << funcName << ": Running optimizations failed!";
        return false;
    }

    if (!graph->RunPass<BytecodeGen>(&function, &irInterface)) {
        LOG(ERROR, BYTECODE_OPTIMIZER) << "Optimizing " << funcName << ": Code generation failed!";
        return false;
    }

    DebugInfoPropagate(function, graph, irInterface);

    function.valueOfFirstParam = static_cast<int64_t>(graph->GetStackSlotsCount()) - 1L;  // Work-around promotion rules
    function.regsNum = static_cast<std::uint32_t>(function.valueOfFirstParam + 1);

    if (auto frameSize = function.GetTotalRegs() + function.GetParamsNum(); frameSize >= NUM_COMPACTLY_ENCODED_REGS) {
        LOG(INFO, BYTECODE_OPTIMIZER) << "Function " << funcName << " has frame size " << frameSize;
    }

    LOG(DEBUG, BYTECODE_OPTIMIZER) << "Optimized " << funcName;

    return true;
}

static bool OptimizeFunction(pandasm::Program *prog, const pandasm::AsmEmitter::PandaFileToPandaAsmMaps *maps,
                             const panda_file::MethodDataAccessor &mda, bool isDynamic, SourceLanguage lang,
                             MethodArenas &arenas)
{
    BytecodeOptIrInterface iface(maps, prog);
    auto name = iface.GetMethodIdByOffset(mda.GetMethodId().GetOffset());
    auto &table = mda.IsStatic() ? prog->functionStaticTable : prog->functionInstanceTable;
    auto it = table.find(name);
    if (it == table.end()) {
        LOG(ERROR, BYTECODE_OPTIMIZER) << "Cannot find function: " << name;
        return false;
    }
    if (SkipFunction(it->second, name)) {
        return false;
    }

    ArenaResizeWrapper graphScope(&arenas.graph);
    ArenaResizeWrapper scratchScope(&arenas.scratch);
    auto *adapter = CreateBytecodeOptimizerRuntimeAdapter(mda.GetPandaFile(), arenas.graph, lang);
    auto method = adapter->GetMethodById(nullptr, mda.GetMethodId().GetOffset());
    compiler::Graph::GraphArgs args {&arenas.graph, &arenas.scratch, Arch::NONE, method, adapter};
    auto *graph = arenas.graph.New<compiler::Graph>(args, nullptr, false, isDynamic, true);
    if (graph == nullptr) {
        return false;
    }
    graph->SetLanguage(lang);
    return OptimizeGraph(graph, it->second, name, iface);
}

struct MethodTask {
    const std::string &name;
    pandasm::Function &function;
};

static bool OptimizeMethod(MethodTask task, ProgramAdapter &adapter, MethodArenas &arenas)
{
    auto &[name, function] = task;
    if (!adapter.Encode(function)) {
        LOG(ERROR, BYTECODE_OPTIMIZER) << "Unable to encode method for optimization: " << name;
        return false;
    }
    ArenaResizeWrapper graphScope(&arenas.graph);
    ArenaResizeWrapper scratchScope(&arenas.scratch);
    auto method = adapter.Method(function, name);
    compiler::Graph::GraphArgs args {&arenas.graph, &arenas.scratch, Arch::NONE, method, &adapter};
    auto *graph = arenas.graph.New<compiler::Graph>(args, nullptr, false, false, true);
    if (graph == nullptr) {
        return false;
    }
    graph->SetLanguage(function.language);
    return OptimizeGraph(graph, function, name, adapter, &adapter.Exceptions());
}

static size_t ThreadCount(size_t methods)
{
    auto limit = g_options.GetThreads();
    // Dumps, trace events and verbose logs must retain program order.
    if (limit <= 1 || methods <= 1 || compiler::PassManager::NeedsBytecodePassRecords() ||
        compiler::g_options.IsCompilerEnableTracing() || compiler::EventWriter::events_file_.is_open() ||
        Logger::IsLoggingOn(Logger::Level::WARNING, Logger::Component::BYTECODE_OPTIMIZER) ||
        Logger::IsLoggingOn(Logger::Level::WARNING, Logger::Component::COMPILER)) {
        return 1;
    }
    return std::min<size_t>({methods, limit, std::max(1U, std::thread::hardware_concurrency())});
}

static bool OptimizeMethods(const ProgramAdapter::Index &index, const std::vector<MethodTask> &methods)
{
    std::atomic<size_t> next {0};
    std::atomic<bool> failed {false};
    auto consume = [&]() {
        ProgramAdapter adapter(index);
        MethodArenas arenas;
        for (;;) {
            size_t i = next.fetch_add(1, std::memory_order_relaxed);
            if (i >= methods.size()) {
                return;
            }
            if (!OptimizeMethod(methods[i], adapter, arenas)) {
                failed.store(true, std::memory_order_relaxed);
            }
        }
    };

    auto worker = [](void *arg) -> void * {
        (*static_cast<decltype(consume) *>(arg))();
        return nullptr;
    };
    // Thread creation can fail under a build-system resource limit. The caller
    // and any workers already started can still drain the entire queue.
    std::vector<pthread_t> threads(ThreadCount(methods.size()) - 1U);
    size_t started = 0;
    while (started < threads.size() && pthread_create(&threads[started], nullptr, worker, &consume) == 0) {
        ++started;
    }
    consume();
    for (size_t i = 0; i < started; ++i) {
        if (pthread_join(threads[i], nullptr) != 0) {
            LOG(FATAL, BYTECODE_OPTIMIZER) << "Could not join optimizer thread";
        }
    }
    return !failed.load(std::memory_order_relaxed);
}

bool OptimizeProgram(pandasm::Program &program)
{
    ASSERT(g_options.GetOptLevel() == 1);
    SetCompilerOptions(false);
    pandasm::AsmEmitter::ClassifyMethods(program);
    const ProgramAdapter::Index index(program);
    std::vector<MethodTask> methods;
    bool result = true;
    for (auto *table : {&program.functionStaticTable, &program.functionInstanceTable}) {
        for (auto &[name, function] : *table) {
            if (function.metadata->IsForeign() || !function.metadata->HasImplementation()) {
                continue;
            }
            if (SkipFunction(function, name)) {
                result = false;
                continue;
            }
            methods.push_back({name, function});
        }
    }
    return OptimizeMethods(index, methods) && result;
}

bool OptimizePandaFile(pandasm::Program *prog, const pandasm::AsmEmitter::PandaFileToPandaAsmMaps *maps,
                       const std::string &pfileName, bool isDynamic)
{
    auto pfile = panda_file::OpenPandaFile(pfileName);
    if (!pfile) {
        LOG(FATAL, BYTECODE_OPTIMIZER) << "Can not open binary file: " << pfileName;
    }

    SetCompilerOptions(isDynamic);
    MethodArenas arenas;
    bool result = true;

    for (uint32_t id : pfile->GetClasses()) {
        panda_file::File::EntityId recordId {id};

        if (pfile->IsExternal(recordId)) {
            continue;
        }

        panda_file::ClassDataAccessor cda {*pfile, recordId};
        auto lang = cda.GetSourceLang().value_or(SourceLanguage::PANDA_ASSEMBLY);

        cda.EnumerateMethods([&](panda_file::MethodDataAccessor &mda) {
            if (!mda.IsExternal() && !mda.IsAbstract() && !mda.IsNative()) {
                result = OptimizeFunction(prog, maps, mda, isDynamic, lang, arenas) && result;
            }
        });
    }

    return result;
}

bool OptimizeBytecode(pandasm::Program *prog, const pandasm::AsmEmitter::PandaFileToPandaAsmMaps *maps,
                      const std::string &pandafileName, bool isDynamic, bool hasMemoryPool)
{
    ASSERT(prog != nullptr);
    ASSERT(maps != nullptr);

    if (!hasMemoryPool) {
        PoolManager::Initialize(PoolType::MALLOC);
    }

    auto res = OptimizePandaFile(prog, maps, pandafileName, isDynamic);

    if (!hasMemoryPool) {
        PoolManager::Finalize();
    }

    return res;
}
}  // namespace ark::bytecodeopt
