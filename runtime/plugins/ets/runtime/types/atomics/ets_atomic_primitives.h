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

#ifndef PANDA_PLUGINS_ETS_RUNTIME_TYPES_ETS_ATOMIC_PRIMITIVES_H
#define PANDA_PLUGINS_ETS_RUNTIME_TYPES_ETS_ATOMIC_PRIMITIVES_H

#include "plugins/ets/runtime/types/ets_object.h"
#include "plugins/ets/runtime/types/ets_primitives.h"

#include <atomic>

namespace ark::ets {

namespace test {
class EtsAtomicPrimitiveMembers;
}  // namespace test

template <class PrimitiveType>
class EtsAtomicPrimitive : public EtsObject {
public:
    static EtsAtomicPrimitive<PrimitiveType> *FromEtsObject(EtsObject *v)
    {
        return reinterpret_cast<EtsAtomicPrimitive<PrimitiveType> *>(v);
    }

    void StoreValue(PrimitiveType v)
    {
        ObjectAccessor::SetFieldPrimitive<PrimitiveType>(this, GetValueOffset(), v, std::memory_order_seq_cst);
    }

    PrimitiveType LoadValue() const
    {
        return ObjectAccessor::GetFieldPrimitive<PrimitiveType>(this, GetValueOffset(), std::memory_order_seq_cst);
    }

    PrimitiveType ExchangeValue(PrimitiveType v)
    {
        return ObjectAccessor::GetAndSetFieldPrimitive<PrimitiveType>(this, GetValueOffset(), v,
                                                                      std::memory_order_seq_cst);
    }

    PrimitiveType CompareAndSwapValue(PrimitiveType expected, PrimitiveType newValue)
    {
        auto result = ObjectAccessor::CompareAndSetFieldPrimitive<PrimitiveType>(
            this, GetValueOffset(), expected, newValue, std::memory_order_seq_cst, true);
        return static_cast<PrimitiveType>(result.second);
    }

    static EtsBoolean IsLockFreeCheck()
    {
        return static_cast<EtsBoolean>(std::atomic<decltype(value_)>::is_always_lock_free);
    }

    PrimitiveType FetchAddValue(PrimitiveType v)
    {
        return ObjectAccessor::GetAndAddFieldPrimitive<PrimitiveType>(this, GetValueOffset(), v,
                                                                      std::memory_order_seq_cst);
    }

    PrimitiveType FetchSubValue(PrimitiveType v)
    {
        return ObjectAccessor::GetAndSubFieldPrimitive<PrimitiveType>(this, GetValueOffset(), v,
                                                                      std::memory_order_seq_cst);
    }

    PrimitiveType FetchAndValue(PrimitiveType v)
    {
        return ObjectAccessor::GetAndBitwiseAndFieldPrimitive<PrimitiveType>(this, GetValueOffset(), v,
                                                                             std::memory_order_seq_cst);
    }

    PrimitiveType FetchOrValue(PrimitiveType v)
    {
        return ObjectAccessor::GetAndBitwiseOrFieldPrimitive<PrimitiveType>(this, GetValueOffset(), v,
                                                                            std::memory_order_seq_cst);
    }

    PrimitiveType FetchXorValue(PrimitiveType v)
    {
        return ObjectAccessor::GetAndBitwiseXorFieldPrimitive<PrimitiveType>(this, GetValueOffset(), v,
                                                                             std::memory_order_seq_cst);
    }

    static constexpr size_t GetValueOffset()
    {
        return MEMBER_OFFSET(EtsAtomicPrimitive<PrimitiveType>, value_);
    }

    EtsAtomicPrimitive<PrimitiveType>() = delete;
    ~EtsAtomicPrimitive<PrimitiveType>() = delete;

private:
    NO_COPY_SEMANTIC(EtsAtomicPrimitive<PrimitiveType>);
    NO_MOVE_SEMANTIC(EtsAtomicPrimitive<PrimitiveType>);

    [[maybe_unused]] PrimitiveType value_;
    friend class test::EtsAtomicPrimitiveMembers;
};

using EtsAtomicBoolean = EtsAtomicPrimitive<EtsBoolean>;
using EtsAtomicInt = EtsAtomicPrimitive<EtsInt>;
using EtsAtomicLong = EtsAtomicPrimitive<EtsLong>;

}  // namespace ark::ets

#endif  // PANDA_PLUGINS_ETS_RUNTIME_TYPES_ETS_ATOMIC_PRIMITIVES_H
