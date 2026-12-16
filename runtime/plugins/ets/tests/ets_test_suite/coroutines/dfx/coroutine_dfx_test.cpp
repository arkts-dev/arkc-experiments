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

#include "plugins/ets/tests/ani/ani_gtest/ani_gtest.h"
#include "runtime/execution/job_execution_context.h"
#include "runtime/execution/job_manager.h"

#include <gtest/gtest.h>

namespace ark::ets::test {

class EtsCoroutineDFXTest : public ani::testing::AniTest {
private:
    std::vector<ani_option> GetExtraAniOptions() override
    {
        return {{"--ext:gc-type=epsilon", nullptr},
                {"--ext:compiler-enable-jit=false", nullptr},
                {"--ext:coroutine-workers-count=1", nullptr}};
    }
};

TEST_F(EtsCoroutineDFXTest, SuspendedMethod)
{
    auto *manager = JobExecutionContext::GetCurrent()->GetManager();
    CallEtsFunction<ani_int>("coroutine_dfx_test", "startWaitCoro");
    manager->ExecuteJobs();

    // A suspended async method has a managed entrypoint but no live stack.
    bool found = false;
    manager->EnumerateJobs([&found](Job *job) {
        if (job->GetStatus() == Job::Status::BLOCKED && job->GetSuspensionContext() != nullptr) {
            found |= job->GetManagedEntrypoint()->GetFullName().find("coroutine_dfx_test.ETSGLOBAL::waiter") !=
                     PandaString::npos;
        }
        return true;
    });
    CallEtsFunction<ani_int>("coroutine_dfx_test", "notify");
    EXPECT_TRUE(found);
}

}  // namespace ark::ets::test
