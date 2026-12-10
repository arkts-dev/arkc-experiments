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

#include <array>
#include <initializer_list>
#include <gtest/gtest.h>

#include "plugins/ets/runtime/ets_panda_file_items.h"
#include "plugins/ets/runtime/ets_vm.h"
#include "plugins/ets/runtime/types/ets_bigint.h"
#include "plugins/ets/runtime/types/ets_method.h"
#include "plugins/ets/tests/runtime/types/ets_test_mirror_classes.h"
#include "runtime/include/thread_scopes.h"
#include "runtime/include/value.h"

namespace ark::ets::test {

class EtsBigIntTest : public testing::Test {
public:
    EtsBigIntTest()
    {
        RuntimeOptions options;
        options.SetShouldLoadBootPandaFiles(true);
        options.SetShouldInitializeIntrinsics(true);
        options.SetCompilerEnableJit(false);
        options.SetGcType("epsilon");
        options.SetLoadRuntimes({"ets"});

        auto stdlib = std::getenv("PANDA_STD_LIB");
        if (stdlib == nullptr) {
            std::cerr << "PANDA_STD_LIB env variable should be set and point to etsstdlib.abc" << std::endl;
            std::abort();
        }
        options.SetBootPandaFiles({stdlib});
        Runtime::Create(options);
    }

    ~EtsBigIntTest() override
    {
        Runtime::Destroy();
    }

    NO_COPY_SEMANTIC(EtsBigIntTest);
    NO_MOVE_SEMANTIC(EtsBigIntTest);

protected:
    static void CheckBigInt(std::initializer_list<EtsInt> digits, EtsInt sign,
                            std::initializer_list<EtsInt> expectedDigits, EtsInt expectedSign, uint32_t expectedHash)
    {
        auto *executionCtx = EtsExecutionContext::GetCurrent();
        auto *thread = executionCtx->GetMT();
        EtsHandleScope scope(executionCtx);
        auto *klass = PlatformTypes(executionCtx)->coreBigInt;
        auto *linker = executionCtx->GetPandaVM()->GetClassLinker();
        ASSERT_TRUE(linker->InitializeClass(executionCtx, klass));
        auto *ctor = klass->GetDirectMethod(panda_file_items::CTOR.data(), "[II:V");
        ASSERT_NE(ctor, nullptr);

        EtsHandle<EtsIntArray> array(executionCtx, EtsIntArray::Create(static_cast<uint32_t>(digits.size())));
        ASSERT_NE(array.GetPtr(), nullptr);
        uint32_t index = 0;
        for (auto digit : digits) {
            array->Set(index++, digit);
        }

        EtsHandle<EtsObject> object(executionCtx, EtsObject::Create(klass));
        ASSERT_NE(object.GetPtr(), nullptr);
        // Exercise the actual public BigInt(ValueArray<int>, int) constructor.
        std::array<Value, 3> args {Value(object->GetCoreType()), Value(array->AsObject()->GetCoreType()), Value(sign)};
        ctor->GetPandaMethod()->Invoke(thread, args.data());
        ASSERT_FALSE(thread->HasPendingException());

        // Mutate the caller's array to ensure published BigInt limbs are not aliased.
        if (array->GetLength() != 0) {
            array->Set(0, 99);
        }
        auto *value = EtsBigInt::FromEtsObject(object.GetPtr());
        ASSERT_NE(value->GetBytes(), nullptr);
        ASSERT_EQ(value->GetBytes()->GetLength(), expectedDigits.size());
        index = 0;
        for (auto digit : expectedDigits) {
            EXPECT_EQ(value->GetBytes()->Get(index++), digit);
        }
        EXPECT_EQ(value->GetSign(), expectedSign);
        EXPECT_EQ(value->GetHashCode(), expectedHash);
    }
};

TEST_F(EtsBigIntTest, BigIntMemoryLayout)
{
    auto *klass = PlatformTypes(EtsExecutionContext::GetCurrent())->coreBigInt;
    MirrorFieldInfo::CompareMemberOffsets(
        klass, {{"bytes", EtsBigInt::GetBytesOffset()}, {"sign", EtsBigInt::GetSignOffset()}});
}

TEST_F(EtsBigIntTest, NormalizeBigInt)
{
    ScopedManagedCodeThread managedScope(ManagedThread::GetCurrent());
    constexpr uint32_t NEGATIVE_42_HASH = 11U;
    CheckBigInt({42, 0, 0}, -1, {42}, -1, NEGATIVE_42_HASH);
    CheckBigInt({42}, -1, {42}, -1, NEGATIVE_42_HASH);
    CheckBigInt({0, 0}, -1, {}, 0, 0U);
    CheckBigInt({42, 0}, 0, {}, 0, 0U);
}

}  // namespace ark::ets::test
