/**
 * Copyright (c) 2021 - 2026 Huawei Device Co., Ltd.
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

#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "compiler/core/compileQueue.h"
#include "compiler/core/emitter.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/diagnostic.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

#include <utility>

namespace ark::es2panda::compiler {

CompileQueue::CompileQueue(size_t threadCount)
{
    threads_.reserve(threadCount);

    for (size_t i = 0; i < threadCount; i++) {
        threads_.push_back(os::thread::ThreadStart(Worker, this));
    }
}

CompileQueue::~CompileQueue()
{
    void *retval = nullptr;

    std::unique_lock<std::mutex> lock(m_);
    terminate_ = true;
    lock.unlock();
    jobsAvailable_.notify_all();

    for (const auto handleId : threads_) {
        os::thread::ThreadJoin(handleId, &retval);
    }
}

static bool ShouldEmit(const public_lib::Context *context, const ir::ScriptFunction *function)
{
    if (function->IsExternal()) {
        return false;
    }
    const auto *owner = function->Signature()->Owner()->GetDeclNode();
    return !owner->HasAnyModifier(ir::ModifierFlags::DECLARE) &&
           context->IsCompilationInput(ir::TopStatement(owner)->AsModule()->Program());
}

void CompileQueue::CompileFunctions(public_lib::Context *context)
{
    auto *emitter = context->emitter;
    uint32_t index = 0;
    for (const auto &buffer : context->contextLiterals) {
        emitter->AddLiteralBuffer(buffer, index++);
    }
    emitter->LiteralBufferIndex() += index;

    ES2PANDA_ASSERT(jobs_.empty());
    for (auto *scope : context->parserProgram->Binder()->FunctionScopes()) {
        if (!ShouldEmit(context, scope->Node()->AsScriptFunction())) {
            continue;
        }
        jobs_.emplace_back(context, scope);
        // Keep at most one instruction arena per encoder, including the caller.
        if (jobs_.size() == threads_.size() + 1U) {
            EncodeBatch(emitter);
        }
    }
    if (!jobs_.empty()) {
        EncodeBatch(emitter);
    }
}

void CompileQueue::EncodeBatch(Emitter *emitter)
{
    if (jobs_.size() == 1U) {
        jobs_.front().Run();
        emitter->AddProgramElement(jobs_.front().GetProgramElement());
        jobs_.clear();
        return;
    }
    std::unique_lock<std::mutex> lock(m_);
    jobsCount_ = jobs_.size();
    lock.unlock();
    jobsAvailable_.notify_all();

    Consume();
    lock.lock();
    jobsFinished_.wait(lock, [this]() { return activeWorkers_ == 0 && jobsCount_ == 0; });
    if (error_ != nullptr) {
        jobs_.clear();
        std::rethrow_exception(std::exchange(error_, nullptr));
    }

    // Merge in declaration order regardless of which worker finished first.
    for (auto &job : jobs_) {
        emitter->AddProgramElement(job.GetProgramElement());
    }
    jobs_.clear();
}

void CompileQueue::Worker(CompileQueue *queue)
{
    while (true) {
        std::unique_lock<std::mutex> lock(queue->m_);
        queue->jobsAvailable_.wait(lock, [queue]() { return queue->terminate_ || queue->jobsCount_ != 0; });

        if (queue->terminate_) {
            return;
        }

        lock.unlock();

        queue->Consume();
        queue->jobsFinished_.notify_one();
    }
}

void CompileQueue::Consume()
{
    std::unique_lock<std::mutex> lock(m_);
    activeWorkers_++;

    while (jobsCount_ > 0) {
        --jobsCount_;
        auto &job = jobs_[jobsCount_];

        lock.unlock();

        try {
            job.Run();
        } catch (const util::ThrowableDiagnostic &) {
            lock.lock();
            if (error_ == nullptr) {
                error_ = std::current_exception();
            }
            continue;
        }
        lock.lock();
    }

    activeWorkers_--;
}

}  // namespace ark::es2panda::compiler
