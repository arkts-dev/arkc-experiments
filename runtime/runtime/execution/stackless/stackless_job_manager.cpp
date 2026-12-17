/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
#include "runtime/execution/stackless/stackless_job_manager.h"

#include "runtime/execution/dfx/async_stack_helper.h"
#include "runtime/execution/stackless/stackless_job_worker_thread.h"
#include "runtime/execution/affinity_mask.h"
#include "runtime/execution/job_worker_group.h"
#include "runtime/execution/job_execution_context.h"
#include "runtime/execution/job_launch.h"
#include "runtime/execution/job_manager.h"
#include "runtime/execution/job_priority.h"
#include "runtime/execution/job_events.h"
#include "runtime/include/exceptions.h"
#include "runtime/include/panda_vm.h"
#include "runtime/include/runtime_notification.h"
#include "runtime/include/thread_scopes.h"

#include "libarkbase/os/mutex.h"

namespace ark {

StacklessJobManager::StacklessJobManager(const JobManagerConfig &config, JobExecCtxFactory factory)
    : JobManager(), config_(config), execCtxFactory_(factory),
      programCompletionEvent_(this)
{
}

void StacklessJobManager::InitializeScheduler(Runtime *runtime, PandaVM *vm)
{
    const auto limit = runtime->GetOptions().GetCoroutinesUserLimit();
    userJobLimit_ = limit == 0 ? USER_JOB_LIMIT : std::min<uint64_t>(limit, USER_JOB_LIMIT);
    GetAsyncStackHelper().Initialize();
    GetAsyncStackHelper().CheckLoadDfxAsyncStackFunc();

    InitializeWorkerIdAllocator();
    CalculateWorkerLimits();
    if (commonWorkersCount_ == 1) {
        SetSchedulingPolicy(CoroutineSchedulingPolicy::ANY_WORKER);
    }
    CreateMainExecutionContext(runtime, vm);
    CreateGeneralWorkers(commonWorkersCount_ - 1, runtime, vm);  // 1 is for MAIN here
    LOG(DEBUG, EXECUTION) << "StacklessJobManager(): successfully created and activated " << GetExistingWorkersCount()
                          << " job execution contexts workers";
}

void StacklessJobManager::InitializeManagedStructures(const JobWorkerThread::CreatePluginObjFunc &createEtsObj)
{
    ASSERT_NATIVE_CODE();
    auto *executionCtx = JobExecutionContext::GetCurrent();
    ASSERT(executionCtx == GetMainThread());

    ScopedManagedCodeThread msc(executionCtx);
    PandaVector<PandaVector<JobWorkerThread::LocalObjectData>> eachWorkerLocalObjects {};

    os::memory::LockHolder l {workersLock_};

    createWorkerObjects_ = createEtsObj;
    auto numWorkers = workers_.size();
    workersLock_.Unlock();

    eachWorkerLocalObjects.reserve(numWorkers);
    for (size_t i = 0; i < numWorkers; i++) {
        eachWorkerLocalObjects.push_back(JobWorkerThread::CreateWorkerLocalObjects(createEtsObj));
    }
    workersLock_.Lock();
    ASSERT(numWorkers == workers_.size());

    int i = 0;
    for (auto *w : workers_) {
        w->InitWorkerLocalObjects(std::move(eachWorkerLocalObjects[i++]));
        w->CacheLocalObjectsInExecutionCtx();
    }
}

void StacklessJobManager::WaitForDeregistration()
{
    // precondition: MAIN is already in the native mode
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::WaitForDeregistation(): STARTED";
    GetCurrentWorker()->DestroyCallbackPoster();
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::WaitForDeregistation(): waiting for other jobs to complete";
    // block till only schedule loop jobs are present
    WaitForMutatorJobsCompletion();

    LOG(DEBUG, EXECUTION) << "StacklessJobManager::WaitForDeregistation(): stopping workers";
    {
        os::memory::LockHolder lock(workersLock_);
        for (auto *worker : workers_) {
            worker->Deactivate();
        }
        while (activeWorkersCount_ > 1) {  // 1 is for MAIN
            workersCv_.Wait(&workersLock_);
        }
    }

    LOG(DEBUG, EXECUTION) << "StacklessJobManager::WaitForDeregistation(): stopping await loop on the main worker";

    // MAIN finished, all workers are deleted, no active jobs remain
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::WaitForDeregistation(): DONE";
}

void StacklessJobManager::Finalize()
{
    DestroyMainExecutionContext();
}

void StacklessJobManager::RegisterExecutionContext(JobExecutionContext *executionCtx)
{
    os::memory::LockHolder lock(jobCtxListLock_);
    jobExecCtxs_.insert(executionCtx);
    [[maybe_unused]] bool registered = RegisterJob(executionCtx->GetJob());
    ASSERT(registered);
    executionCtx->GetVM()->GetGC()->OnMutatorCreate(executionCtx);
}

bool StacklessJobManager::TerminateExecutionContext(JobExecutionContext *executionCtx)
{
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::TerminateExecutionContext() started";
    executionCtx->NativeCodeEnd();
    executionCtx->UpdateStatus(MutatorStatus::TERMINATING);
    {
        os::memory::LockHolder lList(jobCtxListLock_);
        jobExecCtxs_.erase(executionCtx);

        executionCtx->CollectTLABMetrics();
        executionCtx->ClearTLAB();

        executionCtx->DestroyInternalResources(mem::MutatorUnregistrationMode::UNREGISTER);
        executionCtx->UpdateStatus(MutatorStatus::FINISHED);
    }
    Runtime::GetCurrent()->GetNotificationManager()->ThreadEndEvent(executionCtx);

    RemoveJobFromRegistry(executionCtx->GetJob());
    return false;
}

LaunchResult StacklessJobManager::Launch(Job *job, const LaunchParams &params)
{
    if (UNLIKELY(!RegisterJob(job))) {
        ThrowCoroutinesLimitExceedError("Reached the limit for the number of active jobs.");
        return LaunchResult::RESOURCE_LIMIT_EXCEED;
    }
    job->SetAsyncStackID(GetAsyncStackHelper().CollectAsyncStack(dfx::StackType::STACK_TYPE_LAUNCH,
                                                                dfx::AsyncStackHelper::DEFAULT_STACK_DEPTH));
    if (params.launchImmediately) {
        auto *worker = GetCurrentWorker();
        job->SetAffinityMask(AffinityMask::FromGroupId(JobWorkerThreadGroup::GenerateExactWorkerId(worker->GetId())));
        worker->AddJobAndExecute(job);
        return LaunchResult::OK;
    }
    {
        os::memory::LockHolder lock(workersLock_);
        auto [worker, mask] = ChooseWorkerForJob(params);
        if (worker != nullptr) {
            job->SetAffinityMask(mask);
            if (params.startEvent != nullptr) {
                worker->AddJobWithDependency(job, params.startEvent);
            } else {
                worker->AddRunnableJob(job);
            }
            return LaunchResult::OK;
        }
    }
    RemoveJobFromRegistry(job);
    DestroyJob(job);
    ThrowRuntimeException("Unable to launch job: no suitable worker was found");
    return LaunchResult::NO_SUITABLE_WORKER;
}

void StacklessJobManager::ExecuteJobs()
{
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::ExecuteJobs() request from " << Job::GetCurrent()->GetName();
    GetCurrentWorker()->ExecuteJobs();
}

void StacklessJobManager::Await(JobEvent *awaitee) RELEASE(awaitee)
{
    ASSERT(awaitee != nullptr);

    [[maybe_unused]] auto *waiter = Job::GetCurrent();
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::Await started by " + waiter->GetName();

    GetCurrentWorker()->WaitForEvent(awaitee);
    // NB: at this point the awaitee should not be deleted
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::Await finished by " + waiter->GetName();
}

void StacklessJobManager::UnblockWaiters(JobEvent *blocker)
{
#ifndef NDEBUG
    {
        os::memory::LockHolder lkBlocker(*blocker);
        ASSERT(blocker->Happened());
    }
#endif

    os::memory::LockHolder lkWorkers(workersLock_);
    for (auto *w : workers_) {
        w->UnblockWaiters(blocker);
    }
}

void StacklessJobManager::AwaitAsynchronous(JobEvent *awaitee)
{
    ASSERT(awaitee != nullptr);
    GetCurrentWorker()->AddJobWithDependency(Job::GetCurrent(), awaitee);
}

JobExecutionContext *StacklessJobManager::AttachExclusiveWorker(Runtime *runtime, PandaVM *vm)
{
    // actually we need this lock due to worker limit
    os::memory::LockHolder eWorkerLock(eWorkerCreationLock_);

    if (IsExclusiveWorkersLimitReached()) {
        return nullptr;
    }

    return CreateExclusiveExecutionContext(runtime, vm, "[e-worker] ");
}

bool StacklessJobManager::DetachExclusiveWorker(const std::function<void()> &onExit)
{
    auto *eWorker = GetCurrentWorker();
    if (!eWorker->InExclusiveMode()) {
        LOG(DEBUG, EXECUTION) << "Trying to destroy not exclusive worker";
        return false;
    }

    {
        os::memory::LockHolder lock(workersLock_);
        eWorker->DisableForCrossWorkersLaunch();
    }

    eWorker->DestroyCallbackPoster();
    eWorker->CompleteAllAffinedJobs();

    // Draining may execute arbitrary code, including starting another thread. Only
    // serialize publication and slot release with the admission check in Attach.
    eWorkerCreationLock_.Lock();
    if (onExit) {
        onExit();
    }

    eWorker->Deactivate();

    eWorker->DestroyLocalStorage();

    auto *eaExecCtx = eWorker->GetSchedulerExecutionCtx();
    DestroyExecutionContext(eaExecCtx);

    // Once the last exclusive worker disappears the main thread may destroy
    // this manager. Publish its removal and signal completion under the same
    // lock that the main thread uses to decide whether it can exit.
    os::memory::LockHolder completion(programCompletionLock_);
    OnWorkerShutdown(eWorker);
    eWorkerCreationLock_.Unlock();
    if (AllJobsAreExecuted()) {
        programCompletionEvent_.Happen();
    }
    return true;
}

bool StacklessJobManager::IsExclusiveWorkersLimitReached() const
{
    bool limitIsReached = GetActiveWorkersCount() - commonWorkersCount_ >= exclusiveWorkersLimit_;
    LOG_IF(limitIsReached, DEBUG, EXECUTION) << "The programm reached the limit of exclusive workers";
    return limitIsReached;
}

void StacklessJobManager::CreateGeneralWorkers(size_t howMany, Runtime *runtime, PandaVM *vm)
{
    if (howMany == 0) {
        LOG(DEBUG, EXECUTION)
            << "StacklessJobManager::CreateGeneralWorkers(): creation of zero workers requested, skipping...";
        return;
    }
    os::memory::LockHolder lh(workersLock_);
    auto wCountBeforeCreation = activeWorkersCount_;
    for (uint32_t i = 0; i < howMany; ++i) {
        CreateWorker(runtime, vm, "worker ");
    }
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::CreateGeneralWorkers(): waiting for workers startup";
    while (activeWorkersCount_ != howMany + wCountBeforeCreation) {
        workersCv_.Wait(&workersLock_);
    }
}

void StacklessJobManager::FinalizeGeneralWorkers(size_t howMany, [[maybe_unused]] Runtime *runtime,
                                                 [[maybe_unused]] PandaVM *vm)
{
    struct EntrypointParam {
        explicit EntrypointParam(size_t wCount, JobManager *jobMan) : wCount_(wCount), workerFinalizationEvent(jobMan)
        {
        }

        // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
        const size_t wCount_;
        BlockingEvent workerFinalizationEvent;
        std::atomic<uint32_t> finalizedWorkersCount = 0;
        // NOLINTEND(misc-non-private-member-variables-in-classes)
    };

    auto wCountBeforeFinalization = GetActiveWorkersCount();
    ASSERT(wCountBeforeFinalization > howMany);

    auto entrypointParam = EntrypointParam(howMany, this);
    auto jobEntrypoint = [](void *param) {
        auto *finalizee = static_cast<StacklessJobWorkerThread *>(JobExecutionContext::GetCurrent()->GetWorker());
        finalizee->CompleteAllAffinedJobs();
        finalizee->Deactivate();
        auto *entryParams = reinterpret_cast<EntrypointParam *>(param);
        // Atomic with relaxed order reason: synchronization is not required
        if (entryParams->finalizedWorkersCount.fetch_add(1, std::memory_order_relaxed) == entryParams->wCount_ - 1) {
            entryParams->workerFinalizationEvent.Happen();
        }
    };

    for (auto i = 0U; i < howMany; i++) {
        auto *finWorker = ChooseWorkerForFinalization();
        auto epInfo = Job::NativeEntrypointInfo {jobEntrypoint, &entrypointParam};
        auto *job =
            CreateJob("[finalization job]", std::move(epInfo), JobPriority::CRITICAL_PRIORITY, Job::Type::FINALIZER);
        ASSERT(job != nullptr);
        [[maybe_unused]] bool registered = RegisterJob(job);
        ASSERT(registered);
        finWorker->AddRunnableJob(job);
    }

    entrypointParam.workerFinalizationEvent.Lock();
    GetCurrentWorker()->ExecuteJobsUntilHappened(&entrypointParam.workerFinalizationEvent);

    os::memory::LockHolder lh(workersLock_);
    while (activeWorkersCount_ != wCountBeforeFinalization - howMany) {
        workersCv_.Wait(&workersLock_);
    }
    ASSERT(activeWorkersCount_ > 0);
}

StacklessJobWorkerThread *StacklessJobManager::ChooseWorkerForFinalization()
{
    os::memory::LockHolder lh(workersLock_);
    auto finWorkerIt = std::find_if(workers_.begin(), workers_.end(), [](auto &&worker) {
        return !worker->IsMainWorker() && !worker->IsDisabledForCrossWorkersLaunch() && !worker->InExclusiveMode();
    });
    ASSERT(finWorkerIt != workers_.end());
    (*finWorkerIt)->DisableForCrossWorkersLaunch();
    return *finWorkerIt;
}

void StacklessJobManager::PreZygoteFork()
{
    WaitForMutatorJobsCompletion();
    FinalizeGeneralWorkers(commonWorkersCount_ - 1, Runtime::GetCurrent(), Runtime::GetCurrent()->GetPandaVM());
}

void StacklessJobManager::PostZygoteFork()
{
    Runtime *runtime = Runtime::GetCurrent();
    CreateGeneralWorkers(commonWorkersCount_ - 1, runtime, runtime->GetPandaVM());
}

void StacklessJobManager::OnWorkerStartup(JobWorkerThread *worker)
{
    worker->OnBeforeWorkerStartup(createWorkerObjects_);
    os::memory::LockHolder lock(workersLock_);
    workers_.push_back(StacklessJobWorkerThread::FromJobWorkerThread(worker));
    ++activeWorkersCount_;
    worker->OnStartup();
    workersCv_.Signal();
    JobManager::OnWorkerStartup(worker);
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::OnWorkerStartup(): COMPLETED, active workers = "
                          << activeWorkersCount_;
}

void StacklessJobManager::OnWorkerShutdown(JobWorkerThread *worker)
{
    os::memory::LockHolder lock(workersLock_);
    auto workerIt = std::find_if(workers_.begin(), workers_.end(), [worker](auto &&w) { return w == worker; });
    workers_.erase(workerIt);
    ReleaseWorkerId(worker->GetId());
    --activeWorkersCount_;
    JobManager::OnWorkerShutdown(worker);
    Runtime::GetCurrent()->GetInternalAllocator()->Delete(worker);
    workersCv_.Signal();
    LOG(DEBUG, EXECUTION) << "StacklessJobManager::OnWorkerShutdown(): COMPLETED, workers left = "
                          << activeWorkersCount_;
}

bool StacklessJobManager::IsRunningThreadExist()
{
    UNREACHABLE();
    return false;
}

size_t StacklessJobManager::GetExistingWorkersCount() const
{
    os::memory::LockHolder lh(workersLock_);
    return workers_.size();
}

JobExecutionContext *StacklessJobManager::CreateExecutionContext(Runtime *runtime, PandaVM *vm, Job *job)
{
    ASSERT(job != nullptr);
    ASSERT(!job->HasEntrypoint());
    auto *execCtx = execCtxFactory_(runtime, vm, job);
    ASSERT(execCtx != nullptr);
    JobExecutionContext::SetCurrent(execCtx);
    execCtx->NativeCodeBegin();
    return execCtx;
}

void StacklessJobManager::DestroyExecutionContext(JobExecutionContext *executionCtx)
{
    ASSERT(executionCtx != nullptr);
    ASSERT(!executionCtx->GetJob()->HasEntrypoint());

    bool unsetCurrent = JobExecutionContext::GetCurrent() == executionCtx;

    executionCtx->GetJob()->SetStatus(Job::Status::TERMINATING);
    TerminateExecutionContext(executionCtx);

    Runtime::GetCurrent()->GetInternalAllocator()->Delete(executionCtx);

    if (unsetCurrent) {
        JobExecutionContext::SetCurrent(nullptr);
    }
}

StacklessJobWorkerThread *StacklessJobManager::GetCurrentWorker()
{
    auto *w = JobExecutionContext::GetCurrent()->GetWorker();
    return StacklessJobWorkerThread::FromJobWorkerThread(w);
}

JobManagerConfig &StacklessJobManager::GetConfig()
{
    return config_;
}

bool StacklessJobManager::EnumerateThreadsImpl(const ThreadManager::Callback &cb, unsigned int incMask,
                                               unsigned int xorMask) const
{
    os::memory::LockHolder lock(jobCtxListLock_);
    for (auto *t : jobExecCtxs_) {
        if (!ApplyCallbackToThread(cb, t, incMask, xorMask)) {
            return false;
        }
    }
    return true;
}

bool StacklessJobManager::EnumerateWorkersImpl([[maybe_unused]] const EnumerateWorkerCallback &cb) const
{
    os::memory::LockHolder lock(workersLock_);
    for (auto *w : workers_) {
        if (!cb(w)) {
            return false;
        }
    }
    return true;
}

void StacklessJobManager::CalculateWorkerLimits()
{
    ASSERT(commonWorkersCount_ == 0);
    ASSERT(exclusiveWorkersLimit_ == 0);

    // 1 is for MAIN
    size_t eWorkersLimit =
        std::min(AffinityMask::MAX_WORKERS_COUNT - 1, static_cast<size_t>(GetConfig().exclusiveWorkersLimit_));

    // create and activate workers
    size_t numberOfAvailableCores = std::max(std::thread::hardware_concurrency() / 4ULL, 2ULL);

    // workaround for issue #21582
    const size_t maxCommonWorkers =
        std::max(AffinityMask::MAX_WORKERS_COUNT - eWorkersLimit, static_cast<size_t>(2ULL));

    commonWorkersCount_ = (GetConfig().workersCount_ == JobManagerConfig::WORKERS_COUNT_AUTO)
                              ? std::min(numberOfAvailableCores, maxCommonWorkers)
                              : std::min(static_cast<size_t>(GetConfig().workersCount_), maxCommonWorkers);
    if (GetConfig().workersCount_ == JobManagerConfig::WORKERS_COUNT_AUTO) {
        LOG(DEBUG, COROUTINES) << "StacklessJobManager(): AUTO mode selected, will set number of coroutine "
                                  "common workers to number of CPUs / 4, but not less than 2 and no more than "
                               << maxCommonWorkers << " = " << commonWorkersCount_;
    }
    exclusiveWorkersLimit_ = std::min(AffinityMask::MAX_WORKERS_COUNT - commonWorkersCount_, eWorkersLimit);

    ASSERT(commonWorkersCount_ > 0);
    ASSERT(commonWorkersCount_ + exclusiveWorkersLimit_ <= AffinityMask::MAX_WORKERS_COUNT);

    LOG(DEBUG, COROUTINES) << "StacklessJobManager(): EWorkers limit is set to " << exclusiveWorkersLimit_
                           << ", when suggested " << eWorkersLimit;
}

void StacklessJobManager::CreateMainExecutionContext(Runtime *runtime, PandaVM *vm)
{
    ASSERT(GetMainThread() == nullptr);
    auto *job = CreateJob("_main_", Job::NoEntrypointInfo {});
    auto *mainCtx = CreateExecutionContext(runtime, vm, job);
    auto *wMain = CreateWorker(runtime, vm, "[main] worker ", false, true, mainCtx);
    OnWorkerStartup(wMain);
    ASSERT(wMain->GetId() == MAIN_WORKER_ID);
    ASSERT(wMain->IsMainWorker());
    ASSERT(wMain->GetSchedulerExecutionCtx() == mainCtx);
    ASSERT(JobExecutionContext::GetCurrent() == mainCtx);
    SetMainThread(mainCtx);
}

void StacklessJobManager::DestroyMainExecutionContext()
{
    ASSERT(GetCurrentWorker()->IsMainWorker());
    OnWorkerShutdown(GetCurrentWorker());
    auto *mainCtx = JobExecutionContext::CastFromMutator(GetMainThread());
    DestroyExecutionContext(mainCtx);
    SetMainThread(nullptr);
}

JobExecutionContext *StacklessJobManager::CreateExclusiveExecutionContext(Runtime *runtime, PandaVM *vm,
                                                                          PandaString workerName)
{
    auto *job = CreateJob("[ea_ctx] " + workerName, Job::NoEntrypointInfo {});
    auto *eaCtx = CreateExecutionContext(runtime, vm, job);
    auto *eaWorker = CreateWorker(runtime, vm, std::move(workerName), true, false, eaCtx);
    OnWorkerStartup(eaWorker);
    ASSERT(eaWorker->InExclusiveMode());
    ASSERT(eaWorker->GetSchedulerExecutionCtx() == eaCtx);
    ASSERT(JobExecutionContext::GetCurrent() == eaCtx);
    return eaCtx;
}

StacklessJobWorkerThread *StacklessJobManager::CreateWorker(Runtime *runtime, PandaVM *vm, PandaString workerName,
                                                            bool inExclusiveMode, bool isMainWorker,
                                                            JobExecutionContext *executionCtx)
{
    auto workerId = AllocateWorkerId();
    workerName += ToPandaString(workerId);
    auto allocator = runtime->GetInternalAllocator();
    auto *worker = allocator->New<StacklessJobWorkerThread>(runtime, vm, std::move(workerName), workerId,
                                                            inExclusiveMode, isMainWorker, executionCtx);
    ASSERT(worker != nullptr);
    return worker;
}

std::pair<StacklessJobWorkerThread *, AffinityMask> StacklessJobManager::ChooseWorkerForJob(const LaunchParams &params)
{
    auto *currentW = GetCurrentWorker();
    auto group = params.groupId;
    if (group == JobWorkerThreadGroup::AnyId()) {
        // A dedicated thread may be blocked in user code. Dispatching an
        // unrelated job there can strand the very callback that unblocks it.
        group = JobWorkerThreadGroup::ExtendGroup(GenerateWorkerGroupId(JobWorkerThreadDomain::GENERAL, {}),
                                                  MAIN_WORKER_ID);
    }
    auto mask = CalcAffinityMask(group);
    StacklessJobWorkerThread *selected = nullptr;
    for (auto *worker : workers_) {
        if (!mask.IsWorkerAllowed(worker->GetId()) || (worker != currentW && worker->IsDisabledForCrossWorkersLaunch())) {
            continue;
        }
        if (selected == nullptr || worker->GetLoadFactor() < selected->GetLoadFactor()) {
            selected = worker;
        }
    }
    return {selected, mask};
}

static bool IsUserJob(const Job *job)
{
    // Worker contexts have no entrypoint. They and finalizers must remain available at the limit.
    return job->GetType() == Job::Type::MUTATOR && job->HasEntrypoint();
}

bool StacklessJobManager::RegisterJob(Job *job)
{
    os::memory::LockHolder lh(jobRegistryLock_);
    if (IsUserJob(job)) {
        if (userJobs_ == userJobLimit_) {
            return false;
        }
        ++userJobs_;
    }
    [[maybe_unused]] auto inserted = jobRegistry_.insert(job).second;
    ASSERT(inserted);
    return true;
}

void StacklessJobManager::RemoveJobFromRegistry(Job *job)
{
    {
        os::memory::LockHolder lh(jobRegistryLock_);
        [[maybe_unused]] auto removed = jobRegistry_.erase(job);
        ASSERT(removed != 0);
        if (IsUserJob(job)) {
            ASSERT(userJobs_ != 0);
            --userJobs_;
        }
    }
    CheckProgramCompletion();
}

bool StacklessJobManager::EnumerateJobsImpl(const EnumerateJobsCallback &cb) const
{
    os::memory::LockHolder lh(jobRegistryLock_);
    for (auto *job : jobRegistry_) {
        if (!cb(job)) {
            return false;
        }
    }
    return true;
}

void StacklessJobManager::WaitForMutatorJobsCompletion()
{
    // CC-OFFNXT(G.CTL.03): false positive
    while (true) {
        GetCurrentWorker()->GetSchedulerExecutionCtx()->ListUnhandledEventsOnProgramExit();
        {
            os::memory::LockHolder lkCompletion(programCompletionLock_);
            if (AllJobsAreExecuted() && (GetExclusiveWorkersCount() == 0)) {
                return;
            }
            programCompletionEvent_.SetNotHappened();
            programCompletionEvent_.Lock();
        }
        GetCurrentWorker()->ExecuteJobsUntilHappened(&programCompletionEvent_);
        LOG(DEBUG, COROUTINES) << "StacklessJobManager::WaitForMutatorJobsCompletion(): possibly "
                                  "spurious wakeup from wait...";
    }
}

void StacklessJobManager::CheckProgramCompletion()
{
    os::memory::LockHolder lkCompletion(programCompletionLock_);

    if (AllJobsAreExecuted()) {
        LOG(DEBUG, EXECUTION) << "StacklessJobManager::CheckProgramCompletion(): all jobs finished execution!";
        programCompletionEvent_.Happen();
    } else {
        LOG(DEBUG, EXECUTION) << "StacklessJobManager::CheckProgramCompletion(): still "
                              << GetRegisteredJobsCount() - GetActiveWorkersCount() << " jobs exist...";
    }
}

bool StacklessJobManager::AllJobsAreExecuted() const
{
    return GetRegisteredJobsCount() <= GetActiveWorkersCount();
}

size_t StacklessJobManager::GetActiveWorkersCount() const
{
    os::memory::LockHolder lkWorkers(workersLock_);
    return activeWorkersCount_;
}

size_t StacklessJobManager::GetExclusiveWorkersCount() const
{
    size_t exclusiveWorkersCount = 0;
    os::memory::LockHolder lkWorkers(workersLock_);
    for (auto *worker : workers_) {
        if (worker->InExclusiveMode()) {
            exclusiveWorkersCount++;
        }
    }
    return exclusiveWorkersCount;
}

size_t StacklessJobManager::GetRegisteredJobsCount() const
{
    os::memory::LockHolder lkWorkers(jobRegistryLock_);
    return jobRegistry_.size();
}

}  // namespace ark
