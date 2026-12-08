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

#include "plugins/ets/runtime/types/ets_object.h"
#include <atomic>
#include <cstdint>
#include "plugins/ets/runtime/ets_execution_context.h"
#include "plugins/ets/runtime/ets_coroutine.h"
#include "runtime/handle_base-inl.h"

namespace ark::ets {

/* static */
EtsObject *EtsObject::Create(EtsExecutionContext *executionCtx, EtsClass *klass)
{
    ASSERT_HAVE_ACCESS_TO_MANAGED_OBJECTS();
    ASSERT(klass != nullptr);
    return static_cast<EtsObject *>(ObjectHeader::Create(executionCtx->GetMT(), klass->GetRuntimeClass()));
}

/* static */
EtsObject *EtsObject::Create(EtsClass *klass)
{
    return Create(EtsExecutionContext::GetCurrent(), klass);
}

/* static */
EtsObject *EtsObject::CreateNonMovable(EtsClass *klass)
{
    ASSERT(klass != nullptr);
    return static_cast<EtsObject *>(ObjectHeader::CreateNonMovable(klass->GetRuntimeClass()));
}

uint32_t EtsObject::GetHashCode()
{
    uint32_t hash = 0;
    while (!TryGetHashCode(&hash)) {
    }
    return hash;
}

bool EtsObject::TryGetHashCode(uint32_t *hash)
{
    ASSERT(hash != nullptr);
    // Hash installation uses CAS on the mark word; relaxed ordering is sufficient.
    MarkWord currentMarkWord = ObjectHeader::AtomicGetMark(std::memory_order_relaxed);
    switch (currentMarkWord.GetState()) {
        case MarkWord::STATE_HASHED: {
            *hash = currentMarkWord.GetHash();
            return true;
        }
        case MarkWord::STATE_UNLOCKED: {
            // In STATE_UNLOCKED case we should just set mark word in HASHED_STATE with new hash.
            auto newMarkWord = currentMarkWord.DecodeFromHash(GenerateHashCode());
            // Atomic with relaxed order reason: AtomicSetMark is CAS operation so if 'currentMarkWord' is not actual
            // this commend will find actual one and next load will read it. In this execution branch we have no relaxed
            // or non-atomic store, so release ordering is not needed.
            AtomicSetMark(currentMarkWord, newMarkWord, std::memory_order_relaxed);
            return false;
        }
        default: {
            LOG(FATAL, RUNTIME) << "Error on TryGetHashCode(): invalid state " << currentMarkWord.GetState();
            return true;  // go out of loop
        }
    }
}

/*static*/
uint32_t EtsObject::GenerateHashCode()
{
    auto hash = ObjectHeader::GenerateHashCode();
    // Preserve the existing ETS identity-hash range.
    return hash >> 1U;
}

}  // namespace ark::ets
