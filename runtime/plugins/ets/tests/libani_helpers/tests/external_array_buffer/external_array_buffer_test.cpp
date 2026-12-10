/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include <gtest/gtest.h>
#include "ani_gtest.h"
#include "plugins/ets/runtime/libani_helpers/external_array_buffer.h"

namespace ark::ets::ani_helpers::testing {

class ExternalArrayBufferTest : public ark::ets::ani::testing::AniTest {
public:
    void CheckArrayBuffer(ani_arraybuffer arrayBuffer, uint8_t *externalData, int size)
    {
        uint8_t *data = nullptr;
        size_t length = 0;
        auto status = env_->ArrayBuffer_GetInfo(arrayBuffer, reinterpret_cast<void **>(&data), &length);
        ASSERT_EQ(status, ANI_OK);
        ASSERT_EQ(length, size);
        ASSERT_EQ(data, externalData);
    }
};

void TestFinalizer([[maybe_unused]] void *data, [[maybe_unused]] void *finalizerHint) {}

static void CountFinalization([[maybe_unused]] void *data, void *hint)
{
    ++*static_cast<int *>(hint);
}


TEST_F(ExternalArrayBufferTest, CreateExternalArrayBuffer)
{
    static constexpr int SIZE = 3U;
    std::array<uint8_t, SIZE> buffer = {1U, 2U, 3U};

    ani_arraybuffer arrayBuffer;
    auto status = CreateExternalArrayBuffer(env_, buffer.data(), SIZE, &arrayBuffer);
    ASSERT_EQ(status, ANI_OK);
    CheckArrayBuffer(arrayBuffer, buffer.data(), SIZE);

    ani_arraybuffer finalizableArrayBuffer;
    status = CreateFinalizableArrayBuffer(env_, buffer.data(), SIZE, TestFinalizer, nullptr, &finalizableArrayBuffer);
    ASSERT_EQ(status, ANI_OK);
    CheckArrayBuffer(finalizableArrayBuffer, buffer.data(), SIZE);
}

class ExternalFinalizerTest : public ExternalArrayBufferTest {
public:
    void TearDown() override
    {
        ExternalArrayBufferTest::TearDown();
        EXPECT_EQ(finalized_, 1);
        EXPECT_EQ(detachedFinalized_, 0);
    }

protected:
    // These are valid until VM destruction in TearDown.
    alignas(uintptr_t) std::array<uint8_t, 8> liveStorage_ {};
    alignas(uintptr_t) std::array<uint8_t, 8> detachedStorage_ {};
    int finalized_ = 0;
    int detachedFinalized_ = 0;
};

TEST_F(ExternalFinalizerTest, DetachCancelsOnlyItsFinalizer)
{
    ani_arraybuffer live {};
    ASSERT_EQ(CreateFinalizableArrayBuffer(env_, liveStorage_.data(), liveStorage_.size(), CountFinalization,
                                           &finalized_, &live), ANI_OK);
    ani_arraybuffer detached {};
    ASSERT_EQ(CreateFinalizableArrayBuffer(env_, detachedStorage_.data(), detachedStorage_.size(), CountFinalization,
                                           &detachedFinalized_, &detached), ANI_OK);
    ASSERT_EQ(DetachArrayBuffer(env_, detached), ANI_OK);
    EXPECT_EQ(DetachArrayBuffer(env_, detached), ANI_INVALID_ARGS);
}

TEST_F(ExternalArrayBufferTest, CreateExternalArrayBufferInvalid)
{
    static constexpr int SIZE = 3U;
    static constexpr int OFFSET = 1U;
    std::array<uint8_t, SIZE + OFFSET> buffer {};
    uint8_t *unalignedPtr = buffer.data() + OFFSET;

    ani_arraybuffer arrayBuffer;
    auto status = CreateExternalArrayBuffer(env_, unalignedPtr, SIZE, &arrayBuffer);
    ASSERT_EQ(status, ANI_INVALID_ARGS);
    status = CreateFinalizableArrayBuffer(env_, unalignedPtr, SIZE, TestFinalizer, nullptr, &arrayBuffer);
    ASSERT_EQ(status, ANI_INVALID_ARGS);
}

}  // namespace ark::ets::ani_helpers::testing
