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

#include <gtest/gtest.h>

#include "include/thread_scopes.h"
#include "plugins/ets/runtime/ets_vm.h"
#include "plugins/ets/runtime/types/ets_class.h"
#include "plugins/ets/runtime/types/ets_std_core_array.h"
#include "plugins/ets/runtime/types/ets_string.h"
#include "plugins/ets/tests/runtime/types/ets_test_mirror_classes.h"

namespace ark::ets::test {

class EtsStdCoreArrayTest : public testing::Test {
public:
    EtsStdCoreArrayTest()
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
        ManagedThread *thread = ManagedThread::GetCurrent();
        vm_ = PandaEtsVM::GetCurrent();

        coreStringClass_ = PlatformTypes(thread)->coreString;
    }

    ~EtsStdCoreArrayTest() override
    {
        Runtime::Destroy();
    }

    NO_COPY_SEMANTIC(EtsStdCoreArrayTest);
    NO_MOVE_SEMANTIC(EtsStdCoreArrayTest);

    static std::vector<MirrorFieldInfo> GetMembers()
    {
        return std::vector<MirrorFieldInfo> {MIRROR_FIELD_INFO(EtsStdCoreArray, actualLength_, "actualLength"),
                                             MIRROR_FIELD_INFO(EtsStdCoreArray, buffer_, "buffer")};
    }

    void CheckObjectIsString(ManagedThread *thread, EtsObject *obj, std::string_view expected)
    {
        ASSERT_FALSE(thread->HasPendingException());
        ASSERT_NE(obj, nullptr);
        ASSERT_TRUE(obj->IsInstanceOf(coreStringClass_));
        ASSERT_TRUE(EtsString::FromEtsObject(obj)->IsEqual(expected.data()));
    }

    void CheckArrayElements(ManagedThread *thread, EtsHandle<EtsObjectArray> &dataArray)
    {
        for (size_t i = 0, end = dataArray->GetLength(); i < end; ++i) {
            const auto sampleString = std::to_string(i);
            auto *result = dataArray->Get(i);
            CheckObjectIsString(thread, result, sampleString);
        }
    }

public:
    static constexpr size_t ARRAY_LENGTH = 10;

protected:
    PandaEtsVM *vm_ = nullptr;             // NOLINT(misc-non-private-member-variables-in-classes)
    EtsClass *coreStringClass_ = nullptr;  // NOLINT(misc-non-private-member-variables-in-classes)
};

TEST_F(EtsStdCoreArrayTest, MemoryLayout)
{
    EtsClass *klass = PlatformTypes(vm_)->coreArray;
    MirrorFieldInfo::CompareMemberOffsets(klass, GetMembers());
}

TEST_F(EtsStdCoreArrayTest, EtsStdCoreArrayCreate)
{
    auto *thread = ManagedThread::GetCurrent();
    ScopedManagedCodeThread s(thread);

    auto *array = EtsStdCoreArray::Create(EtsExecutionContext::FromMT(thread), ARRAY_LENGTH);
    ASSERT_NE(array, nullptr);
    ASSERT_TRUE(array->IsExactlyStdCoreArray(EtsExecutionContext::FromMT(thread)));

    ASSERT_EQ(array->GetActualLengthFromStdCoreArray(), ARRAY_LENGTH);

    auto *dataArray = array->GetDataFromStdCoreArray();
    ASSERT_NE(dataArray, nullptr);
    // Expect at least `ARRAY_LENGTH` length of array
    ASSERT_GE(dataArray->GetLength(), ARRAY_LENGTH);

    EtsInt length = 0;
    ASSERT_TRUE(array->GetLength(EtsExecutionContext::FromMT(thread), &length));
    ASSERT_FALSE(thread->HasPendingException());
    ASSERT_EQ(length, ARRAY_LENGTH);
}

TEST_F(EtsStdCoreArrayTest, GetRef)
{
    auto *thread = ManagedThread::GetCurrent();
    auto *executionCtx = EtsExecutionContext::FromMT(thread);
    ScopedManagedCodeThread s(thread);
    EtsHandleScope hs(executionCtx);

    EtsHandle array(executionCtx, EtsStdCoreArray::Create(executionCtx, ARRAY_LENGTH));
    ASSERT_NE(array.GetPtr(), nullptr);

    EtsHandle dataArray(executionCtx, array->GetDataFromStdCoreArray());
    for (size_t i = 0; i < ARRAY_LENGTH; ++i) {
        const auto sampleString = std::to_string(i);
        auto *str = EtsString::CreateFromUtf8(sampleString.c_str(), sampleString.size());
        ASSERT_NE(str, nullptr);
        dataArray->Set(i, str->AsObject());

        // Check that `GetRef` works correctly
        auto result = array->GetRef(executionCtx, i);
        ASSERT_TRUE(result.has_value());
        CheckObjectIsString(thread, *result, sampleString);
    }
}

TEST_F(EtsStdCoreArrayTest, StdCoreArrayGet)
{
    auto *thread = ManagedThread::GetCurrent();
    auto *executionCtx = EtsExecutionContext::FromMT(thread);
    ScopedManagedCodeThread s(thread);
    EtsHandleScope hs(executionCtx);

    EtsHandle array(executionCtx, EtsStdCoreArray::Create(executionCtx, ARRAY_LENGTH));
    ASSERT_NE(array.GetPtr(), nullptr);

    EtsHandle dataArray(executionCtx, array->GetDataFromStdCoreArray());
    for (size_t i = 0; i < ARRAY_LENGTH; ++i) {
        const auto sampleString = std::to_string(i);
        auto *str = EtsString::CreateFromUtf8(sampleString.c_str(), sampleString.size());
        ASSERT_NE(str, nullptr);
        dataArray->Set(i, str->AsObject());

        // Check that `GetRef` works correctly
        EtsObject *result = array->StdCoreArrayGet(i);
        CheckObjectIsString(thread, result, sampleString);
    }
}

TEST_F(EtsStdCoreArrayTest, GetRefWithError)
{
    auto *thread = ManagedThread::GetCurrent();
    auto *executionCtx = EtsExecutionContext::FromMT(thread);
    ScopedManagedCodeThread s(thread);
    EtsHandleScope hs(executionCtx);

    EtsHandle array(executionCtx, EtsStdCoreArray::Create(executionCtx, ARRAY_LENGTH));
    ASSERT_NE(array.GetPtr(), nullptr);

    auto result = array->GetRef(executionCtx, ARRAY_LENGTH);
    ASSERT_FALSE(result.has_value());
    ASSERT_TRUE(thread->HasPendingException());
}

TEST_F(EtsStdCoreArrayTest, SetRef)
{
    auto *thread = ManagedThread::GetCurrent();
    auto *executionCtx = EtsExecutionContext::FromMT(thread);
    ScopedManagedCodeThread s(thread);
    EtsHandleScope hs(executionCtx);

    EtsHandle array(executionCtx, EtsStdCoreArray::Create(executionCtx, ARRAY_LENGTH));
    ASSERT_NE(array.GetPtr(), nullptr);

    EtsHandle dataArray(executionCtx, array->GetDataFromStdCoreArray());
    for (size_t i = 0; i < ARRAY_LENGTH; ++i) {
        const auto sampleString = std::to_string(i);
        auto *expectedString = EtsString::CreateFromUtf8(sampleString.c_str(), sampleString.size())->AsObject();
        ASSERT_TRUE(array->SetRef(executionCtx, i, expectedString));
        ASSERT_FALSE(thread->HasPendingException());

        auto *result = dataArray->Get(i);
        CheckObjectIsString(thread, result, sampleString);
    }
    CheckArrayElements(thread, dataArray);
}

TEST_F(EtsStdCoreArrayTest, StdCoreArraySet)
{
    auto *thread = ManagedThread::GetCurrent();
    auto *executionCtx = EtsExecutionContext::FromMT(thread);
    ScopedManagedCodeThread s(thread);
    EtsHandleScope hs(executionCtx);

    EtsHandle array(executionCtx, EtsStdCoreArray::Create(executionCtx, ARRAY_LENGTH));
    ASSERT_NE(array.GetPtr(), nullptr);

    EtsHandle dataArray(EtsExecutionContext::FromMT(thread), array->GetDataFromStdCoreArray());
    for (size_t i = 0; i < ARRAY_LENGTH; ++i) {
        const auto sampleString = std::to_string(i);
        auto *expectedString = EtsString::CreateFromUtf8(sampleString.c_str(), sampleString.size())->AsObject();
        array->StdCoreArraySet(i, expectedString);
        ASSERT_FALSE(thread->HasPendingException());

        auto *result = dataArray->Get(i);
        CheckObjectIsString(thread, result, sampleString);
    }
    CheckArrayElements(thread, dataArray);
}

TEST_F(EtsStdCoreArrayTest, SetRefWithError)
{
    auto *thread = ManagedThread::GetCurrent();
    auto *executionCtx = EtsExecutionContext::FromMT(thread);
    ScopedManagedCodeThread s(thread);
    EtsHandleScope hs(executionCtx);

    EtsHandle array(executionCtx, EtsStdCoreArray::Create(executionCtx, ARRAY_LENGTH));
    ASSERT_NE(array.GetPtr(), nullptr);

    auto result = array->SetRef(executionCtx, ARRAY_LENGTH, nullptr);
    ASSERT_FALSE(result);
    ASSERT_TRUE(thread->HasPendingException());
}

}  // namespace ark::ets::test
