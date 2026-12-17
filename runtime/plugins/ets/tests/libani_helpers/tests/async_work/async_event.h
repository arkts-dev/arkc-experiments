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

#ifndef ETS_ANI_HELPERS_TESTS_ASYNC_EVENT_H
#define ETS_ANI_HELPERS_TESTS_ASYNC_EVENT_H

#include "runtime/execution/stackless/stackless_job_manager.h"
#include "runtime/execution/stackless/stackless_job_worker_thread.h"

namespace ark::ets::ani_helpers::testing {

class AsyncEvent {
public:
    // Completion may be queued on the calling thread, including with a single worker.
    void Wait()
    {
        auto *manager = static_cast<StacklessJobManager *>(JobExecutionContext::GetCurrent()->GetManager());
        event_.Lock();
        manager->GetCurrentWorker()->ExecuteJobsUntilHappened(&event_);
    }

    void Fire()
    {
        event_.Happen();
    }

private:
    BlockingEvent event_ {JobExecutionContext::GetCurrent()->GetManager()};
};

}  // namespace ark::ets::ani_helpers::testing

#endif  // ETS_ANI_HELPERS_TESTS_ASYNC_EVENT_H
