/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
#include "plugins/ets/runtime/ets_coroutine.h"
#include "plugins/ets/runtime/ets_exceptions.h"
#include "plugins/ets/runtime/ets_platform_types.h"
#include "plugins/ets/runtime/ets_utils.h"
#include "plugins/ets/runtime/types/ets_method.h"
#include "plugins/ets/runtime/types/ets_promise.h"
#include "runtime/execution/job_worker_group.h"
#include "runtime/include/runtime.h"

namespace ark::ets::intrinsics {

static void Schedule(EtsExecutionContext *ctx, EtsObject *callback, JobWorkerThreadGroup::Id group, EtsPromise *result)
{
    auto *manager = JobExecutionContext::GetCurrent()->GetManager();
    if (manager->IsJobSwitchDisabled()) {
        ThrowEtsException(ctx, PlatformTypes(ctx)->coreInvalidJobOperationError,
                          "Cannot schedule work in the current context");
        return;
    }
    auto *storage = ctx->GetPandaVM()->GetGlobalObjectStorage();
    auto *ref = result == nullptr ? nullptr : storage->Add(result->GetCoreType(), mem::Reference::ObjectType::GLOBAL);
    auto *event = Runtime::GetCurrent()->GetInternalAllocator()->New<CompletionEvent>(ref, manager);
    auto *method = callback->GetClass()->ResolveVirtualMethod(PlatformTypes(ctx)->function0Invoke);
    auto entry = Job::ManagedEntrypointInfo {event, method->GetPandaMethod(), {Value(callback->GetCoreType())}};
    bool timer = result == nullptr;
    auto *job =
        manager->CreateJob(method->GetFullName(), std::move(entry),
                           timer ? EtsCoroutine::TIMER_CALLBACK : EtsCoroutine::LAUNCH, Job::Type::MUTATOR, timer);
    auto status = manager->Launch(job, LaunchParams {job->GetPriority(), group});
    if (status != LaunchResult::OK) {
        ASSERT(ctx->GetMT()->HasPendingException());
        if (status == LaunchResult::RESOURCE_LIMIT_EXCEED) {
            manager->DestroyJob(job);
        }
        if (ref != nullptr) {
            storage->Remove(ref);
        }
    }
}

extern "C" EtsPromise *EtsLaunchInternalPromiseNative(ObjectHeader *func, EtsInt worker)
{
    auto *ctx = EtsExecutionContext::GetCurrent();
    EtsHandleScope scope(ctx);
    EtsHandle<EtsObject> callback(ctx, EtsObject::FromCoreType(func));
    EtsHandle<EtsPromise> result(ctx, EtsPromise::Create(ctx));
    auto group = worker == -1 ? JobWorkerThreadGroup::AnyId() : JobWorkerThreadGroup::GenerateExactWorkerId(worker);
    Schedule(ctx, callback.GetPtr(), group, result.GetPtr());
    return result.GetPtr();
}

extern "C" void EtsLaunchSameWorker(ObjectHeader *callback)
{
    auto id = JobExecutionContext::GetCurrent()->GetWorker()->GetId();
    Schedule(EtsExecutionContext::GetCurrent(), EtsObject::FromCoreType(callback),
             JobWorkerThreadGroup::GenerateExactWorkerId(id), nullptr);
}

}  // namespace ark::ets::intrinsics
