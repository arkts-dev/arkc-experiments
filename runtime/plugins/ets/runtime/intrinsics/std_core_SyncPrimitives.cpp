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
#include "plugins/ets/runtime/types/ets_sync_primitives.h"
#include "plugins/ets/runtime/ets_platform_types.h"
#include "plugins/ets/runtime/ets_utils.h"
#include "plugins/ets/runtime/ets_exceptions.h"

namespace ark::ets::intrinsics {

void EtsMutexLock(EtsMutex *mutex)
{
    ASSERT(mutex->GetClass() == PlatformTypes()->coreMutex);
    mutex->Lock();
}

void EtsMutexUnlock(EtsMutex *mutex)
{
    ASSERT(mutex->GetClass() == PlatformTypes()->coreMutex);
    if (!mutex->IsHeld()) {
        ThrowEtsException(EtsExecutionContext::GetCurrent(), PlatformTypes()->coreIllegalLockStateError,
                          "Unable to unlock Mutex: state is already unlocked");
        return;
    }
    mutex->Unlock();
}

void EtsEventWait(EtsEvent *event)
{
    ASSERT(event->GetClass() == PlatformTypes()->coreEvent);
    event->Wait();
}

void EtsEventFire(EtsEvent *event)
{
    ASSERT(event->GetClass() == PlatformTypes()->coreEvent);
    event->Fire();
}

void EtsCondVarWait(EtsCondVar *condVar, EtsMutex *mutex)
{
    auto *executionCtx = EtsExecutionContext::GetCurrent();
    ASSERT(condVar->GetClass() == PlatformTypes(executionCtx)->coreCondVar);
    ASSERT(mutex->GetClass() == PlatformTypes(executionCtx)->coreMutex);
    EtsHandleScope scope(executionCtx);
    EtsHandle<EtsMutex> hMutex(executionCtx, mutex);
    condVar->Wait(hMutex);
}

void EtsCondVarNotifyOne(EtsCondVar *condVar, EtsMutex *mutex)
{
    ASSERT(condVar->GetClass() == PlatformTypes()->coreCondVar);
    ASSERT(mutex->GetClass() == PlatformTypes()->coreMutex);
    condVar->NotifyOne(mutex);
}

void EtsCondVarNotifyAll(EtsCondVar *condVar, EtsMutex *mutex)
{
    ASSERT(condVar->GetClass() == PlatformTypes()->coreCondVar);
    ASSERT(mutex->GetClass() == PlatformTypes()->coreMutex);
    condVar->NotifyAll(mutex);
}

void EtsQueueSpinlockGuard(EtsQueueSpinlock *spinlock, ObjectHeader *callback)
{
    ASSERT(spinlock->GetClass() == PlatformTypes()->coreQueueSpinlock);
    auto *executionCtx = EtsExecutionContext::GetCurrent();
    EtsHandleScope scope(executionCtx);
    EtsHandle<EtsQueueSpinlock> hSpinlock(executionCtx, spinlock);
    EtsHandle<EtsObject> hCallback(executionCtx, EtsObject::FromCoreType(callback));
    EtsQueueSpinlock::Guard guard(hSpinlock);
    LambdaUtils::InvokeVoid(executionCtx->GetMT(), hCallback.GetPtr());
}

void EtsReadLock(EtsRWLock *rwLock)
{
    ASSERT(rwLock->GetClass() == PlatformTypes()->coreRWLock);
    rwLock->ReadLock();
}

void EtsReadUnlock(EtsRWLock *rwLock)
{
    ASSERT(rwLock->GetClass() == PlatformTypes()->coreRWLock);
    auto state = rwLock->GetState();
    if (EtsRWLock::State::IsUnlocked(state) || EtsRWLock::State::HasWriteLock(state)) {
        ThrowEtsException(EtsExecutionContext::GetCurrent(), PlatformTypes()->coreIllegalLockStateError,
                          "Unable to unlock ReadLock: state is already unlocked or write-locked");
        return;
    }
    rwLock->Unlock();
}

void EtsWriteLock(EtsRWLock *rwLock)
{
    ASSERT(rwLock->GetClass() == PlatformTypes()->coreRWLock);
    rwLock->WriteLock();
}

void EtsWriteUnlock(EtsRWLock *rwLock)
{
    ASSERT(rwLock->GetClass() == PlatformTypes()->coreRWLock);
    auto state = rwLock->GetState();
    if (EtsRWLock::State::IsUnlocked(state) || EtsRWLock::State::HasReadLock(state)) {
        ThrowEtsException(EtsExecutionContext::GetCurrent(), PlatformTypes()->coreIllegalLockStateError,
                          "Unable to unlock WriteLock: state is already unlocked or read-locked");
        return;
    }
    rwLock->Unlock();
}

int64_t GetCoroutineCount()
{
    int64_t count = 0;
    JobExecutionContext::GetCurrent()->GetManager()->EnumerateJobs([&count](Job *) {
        ++count;
        return true;
    });
    return count;
}

}  // namespace ark::ets::intrinsics
