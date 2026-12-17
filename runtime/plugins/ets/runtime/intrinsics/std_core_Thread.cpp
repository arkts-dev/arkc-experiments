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

#include "intrinsics.h"
#include "libarkbase/os/mutex.h"
#include "plugins/ets/runtime/ets_execution_context.h"
#include "plugins/ets/runtime/ets_utils.h"
#include "plugins/ets/runtime/ets_vm.h"
#include "plugins/ets/runtime/intrinsics/helpers/intrinsic_promise_impl.h"
#include "plugins/ets/runtime/types/ets_method.h"
#include "plugins/ets/runtime/types/ets_promise.h"
#include "plugins/ets/runtime/types/ets_string.h"
#include "runtime/execution/job_execution_context.h"
#include "runtime/include/thread_scopes.h"

#include <thread>

namespace ark::ets::intrinsics {

// The global handle is the thread identity until its last queued callback returns.
// Worker IDs can be reused, and a managed object may move during collection.
static thread_local mem::Reference *currentCompletion = nullptr;

EtsBoolean StdThreadIsCurrent(EtsPromise *completion)
{
    if (currentCompletion == nullptr) {
        return false;
    }
    auto *storage = EtsExecutionContext::GetCurrent()->GetPandaVM()->GetGlobalObjectStorage();
    return storage->Get(currentCompletion) == completion->GetCoreType();
}

static mem::Reference *RunThread(JobExecutionContext *job, mem::Reference *entry)
{
    ScopedManagedCodeThread managed(job);
    auto *ctx = EtsExecutionContext::FromMT(job);
    auto *storage = ctx->GetPandaVM()->GetGlobalObjectStorage();
    auto *task = EtsObject::FromCoreType(storage->Get(entry));
    storage->Remove(entry);
    Value receiver(task->GetCoreType());
    auto *invoke = task->GetClass()->ResolveVirtualMethod(PlatformTypes(ctx)->function0Invoke);
    invoke->GetPandaMethod()->Invoke(job, &receiver);
    if (!job->HasPendingException()) {
        return nullptr;
    }
    auto *failure = storage->Add(job->GetException(), mem::Reference::ObjectType::GLOBAL);
    job->ClearException();
    return failure;
}

static void CompleteThread(JobExecutionContext *job, mem::Reference *completion, mem::Reference *failure)
{
    ScopedManagedCodeThread managed(job);
    auto *ctx = EtsExecutionContext::FromMT(job);
    auto *storage = ctx->GetPandaVM()->GetGlobalObjectStorage();
    auto *result = EtsPromise::FromCoreType(storage->Get(completion));
    if (failure != nullptr) {
        helpers::EtsPromiseRejectImpl(ctx, result, EtsObject::FromCoreType(storage->Get(failure)));
        storage->Remove(failure);
    } else {
        helpers::EtsPromiseResolveImpl(ctx, result, nullptr);
    }
    currentCompletion = nullptr;
    storage->Remove(completion);
}

EtsPromise *StdThreadStart(ObjectHeader *task, EtsString *name)
{
    auto *ctx = EtsExecutionContext::GetCurrent();
    auto *vm = ctx->GetPandaVM();
    auto *storage = vm->GetGlobalObjectStorage();
    EtsHandleScope scope(ctx);
    EtsHandle<EtsObject> action(ctx, EtsObject::FromCoreType(task));
    EtsHandle<EtsString> threadName(ctx, name);
    EtsHandle<EtsPromise> result(ctx, EtsPromise::Create(ctx));
    auto *entry = storage->Add(action->GetCoreType(), mem::Reference::ObjectType::GLOBAL);
    auto *completion = storage->Add(result->GetCoreType(), mem::Reference::ObjectType::GLOBAL);
    PandaVector<uint8_t> buffer;
    PandaString label(threadName->ConvertToStringView(&buffer));
    bool attached = false;
    {
        ScopedNativeCodeThread native(ctx->GetMT());
        os::memory::Event ready;
        std::thread thread([vm, entry, completion, &label, &ready, &attached]() {
            os::thread::SetThreadName(os::thread::GetNativeHandle(), label.c_str());
            auto *manager = vm->GetJobManager();
            auto *job = manager->AttachExclusiveWorker(Runtime::GetCurrent(), vm);
            attached = job != nullptr;
            ready.Fire();
            if (job != nullptr) {
                currentCompletion = completion;
                auto *failure = RunThread(job, entry);
                manager->DetachExclusiveWorker([&]() { CompleteThread(job, completion, failure); });
            }
        });
        ready.Wait();
        thread.detach();
    }
    if (!attached) {
        storage->Remove(entry);
        storage->Remove(completion);
        ThrowCoroutinesLimitExceedError("Cannot start a dedicated thread");
        return nullptr;
    }
    return result.GetPtr();
}

}  // namespace ark::ets::intrinsics
