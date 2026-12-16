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

#include "plugins/ets/runtime/ets_vm.h"
#include <gtest/gtest.h>

#include "plugins/ets/runtime/ets_exceptions.h"
#include "runtime/include/thread_scopes.h"
#include "types/ets_error.h"
#include "plugins/ets/tests/runtime/types/ets_test_mirror_classes.h"

namespace ark::ets::test {

class EtsErrorTest : public testing::Test {
public:
    EtsErrorTest()
    {
        RuntimeOptions options;
        options.SetShouldLoadBootPandaFiles(true);
        options.SetShouldInitializeIntrinsics(true);
        options.SetCompilerEnableJit(false);
        options.SetGcType("epsilon");
        options.SetLoadRuntimes({"ets"});

        auto stdlib = std::getenv("PANDA_STD_LIB");
        if (stdlib == nullptr) {
            std::cerr << "PANDA_STD_LIB env variable should be set and point to mock_stdlib.abc" << std::endl;
            std::abort();
        }
        options.SetBootPandaFiles({stdlib});

        Runtime::Create(options);
        vm_ = PandaEtsVM::GetCurrent();
    }

    ~EtsErrorTest() override
    {
        Runtime::Destroy();
    }

    NO_COPY_SEMANTIC(EtsErrorTest);
    NO_MOVE_SEMANTIC(EtsErrorTest);

    static std::vector<MirrorFieldInfo> GetErrorMembers()
    {
        return std::vector<MirrorFieldInfo> {
            MIRROR_FIELD_INFO(EtsError, name_, "name_"),
            MIRROR_FIELD_INFO(EtsError, message_, "message_"),
            MIRROR_FIELD_INFO(EtsError, stackLines_, "stackLines"),
            MIRROR_FIELD_INFO(EtsError, stack_, "stack_"),
            MIRROR_FIELD_INFO(EtsError, cause_, "cause_"),
            MIRROR_FIELD_INFO(EtsError, code_, "code_"),
        };
    }

    static ObjectHeader *GetCause(EtsObject *error)
    {
        return ObjectAccessor::GetObject(error, MEMBER_OFFSET(EtsError, cause_));
    }

protected:
    PandaEtsVM *vm_ = nullptr;  // NOLINT(misc-non-private-member-variables-in-classes)
};

// Check both EtsErrorTest and ark::Class<std.core.Error> has the same number of fields
// and at the same offsets
TEST_F(EtsErrorTest, StdCoreErrorMemoryLayout)
{
    EtsClass *errorClass = PlatformTypes(vm_)->coreError;
    MirrorFieldInfo::CompareMemberOffsets(errorClass, GetErrorMembers());
}

TEST_F(EtsErrorTest, NativeExceptionPreservesCause)
{
    auto *thread = ManagedThread::GetCurrent();
    ScopedManagedCodeThread managedScope(thread);
    auto *executionCtx = EtsExecutionContext::FromMT(thread);
    EtsHandleScope scope(executionCtx);
    auto *klass = PlatformTypes(executionCtx)->coreError;
    EtsHandle<EtsObject> cause(executionCtx, SetupEtsException(executionCtx, klass, "original"));
    ASSERT_NE(cause.GetPtr(), nullptr);
    thread->SetException(cause.GetPtr()->GetCoreType());
    auto *error = SetupEtsException(executionCtx, klass, "replacement");
    ASSERT_NE(error, nullptr);
    EXPECT_FALSE(thread->HasPendingException());
    EXPECT_EQ(GetCause(error), cause.GetPtr()->GetCoreType());
}

}  // namespace ark::ets::test
