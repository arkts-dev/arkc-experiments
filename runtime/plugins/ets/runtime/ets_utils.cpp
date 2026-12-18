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

#include "include/managed_thread.h"
#include "plugins/ets/runtime/ets_exceptions.h"
#include "plugins/ets/runtime/ets_platform_types.h"
#include "plugins/ets/runtime/ets_utils.h"
#include "plugins/ets/runtime/types/ets_box_primitive-inl.h"
#include "plugins/ets/runtime/types/ets_class.h"
#include "plugins/ets/runtime/types/ets_field.h"
#include "plugins/ets/runtime/types/ets_method.h"

#include <string>

namespace ark::ets {

EtsObject *GetBoxedValue(EtsExecutionContext *executionCtx, Value value, EtsType type)
{
    switch (type) {
        case EtsType::BOOLEAN:
            return EtsBoxPrimitive<EtsBoolean>::Create(executionCtx, value.GetAs<EtsBoolean>());
        case EtsType::BYTE:
            return EtsBoxPrimitive<EtsByte>::Create(executionCtx, value.GetAs<EtsByte>());
        case EtsType::CHAR:
            return EtsBoxPrimitive<EtsChar>::Create(executionCtx, value.GetAs<EtsChar>());
        case EtsType::SHORT:
            return EtsBoxPrimitive<EtsShort>::Create(executionCtx, value.GetAs<EtsShort>());
        case EtsType::INT:
            return EtsBoxPrimitive<EtsInt>::Create(executionCtx, value.GetAs<EtsInt>());
        case EtsType::LONG:
            return EtsBoxPrimitive<EtsLong>::Create(executionCtx, value.GetAs<EtsLong>());
        case EtsType::FLOAT:
            return EtsBoxPrimitive<EtsFloat>::Create(executionCtx, value.GetAs<EtsFloat>());
        case EtsType::DOUBLE:
            return EtsBoxPrimitive<EtsDouble>::Create(executionCtx, value.GetAs<EtsDouble>());
        default:
            UNREACHABLE();
    }
}

Value GetUnboxedValue(EtsExecutionContext *executionCtx, EtsObject *obj)
{
    auto *cls = obj->GetClass();
    auto ptypes = PlatformTypes(executionCtx);
    if (cls == ptypes->coreBoolean) {
        return Value((reinterpret_cast<EtsBoxPrimitive<EtsBoolean> *>(obj))->GetValue());
    }
    if (cls == ptypes->coreDouble) {
        return Value((reinterpret_cast<EtsBoxPrimitive<EtsDouble> *>(obj))->GetValue());
    }
    if (cls == ptypes->coreInt) {
        return Value((reinterpret_cast<EtsBoxPrimitive<EtsInt> *>(obj))->GetValue());
    }
    if (cls == ptypes->coreByte) {
        return Value((reinterpret_cast<EtsBoxPrimitive<EtsByte> *>(obj))->GetValue());
    }
    if (cls == ptypes->coreShort) {
        return Value((reinterpret_cast<EtsBoxPrimitive<EtsShort> *>(obj))->GetValue());
    }
    if (cls == ptypes->coreLong) {
        return Value((reinterpret_cast<EtsBoxPrimitive<EtsLong> *>(obj))->GetValue());
    }
    if (cls == ptypes->coreFloat) {
        return Value((reinterpret_cast<EtsBoxPrimitive<EtsFloat> *>(obj))->GetValue());
    }
    if (cls == ptypes->coreChar) {
        return Value((reinterpret_cast<EtsBoxPrimitive<EtsChar> *>(obj))->GetValue());
    }
    return Value(reinterpret_cast<ObjectHeader *>(obj));
}

void LambdaUtils::InvokeVoid(ManagedThread *mThread, EtsObject *lambda)
{
    ASSERT(lambda != nullptr);
    ASSERT(lambda->GetClass()->IsFunction());
    auto resolvedMethod = PlatformTypes(mThread)->coreFunctionUnsafeCall;
    EtsMethod *call = lambda->GetClass()->ResolveVirtualMethod(resolvedMethod);

    [[maybe_unused]] EtsHandleScope scope(EtsExecutionContext::FromMT(mThread));
    auto handledLambda = EtsHandle<EtsObject>(EtsExecutionContext::FromMT(mThread), lambda);

    auto argArray = EtsObjectArray::Create(PlatformTypes(mThread)->coreObject, 0U);
    if (UNLIKELY(argArray == nullptr)) {
        ASSERT(mThread->HasPendingException());
        return;
    }

    // NOLINTNEXTLINE(modernize-avoid-c-arrays)
    Value arg[2] = {Value(handledLambda->GetCoreType()), Value(argArray->GetCoreType())};

    auto ret = call->GetPandaMethod()->Invoke(mThread, arg);
    ASSERT(ret.IsReference());

    auto resObj = ret.GetAs<ObjectHeader *>();
    if (resObj != nullptr) {
        ThrowEtsException(EtsExecutionContext::FromMT(mThread), PlatformTypes()->coreClassCastError,
                          std::string(utf::Mutf8AsCString(resObj->ClassAddr<Class>()->GetDescriptor())) +
                              " cannot be cast to void");
    }
}

EtsString *ManglingUtils::GetDisplayNameStringFromField(EtsField *field)
{
    auto fieldNameData = field->GetCoreType()->GetName();
    return EtsString::Resolve(fieldNameData.data, fieldNameData.utf16Length);
}

}  // namespace ark::ets
