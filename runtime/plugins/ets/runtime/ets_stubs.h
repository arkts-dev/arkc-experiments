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

#ifndef PANDA_PLUGINS_ETS_RUNTIME_STUBS_H
#define PANDA_PLUGINS_ETS_RUNTIME_STUBS_H

#include <cstdint>
#include "include/field.h"
#include "plugins/ets/runtime/types/ets_bigint.h"

namespace ark::ets {

class EtsExecutionContext;
class EtsObject;
class EtsClass;
class EtsString;

// Generic comparator for ets reference types
template <bool IS_STRICT = false>
inline bool EtsReferenceEquals(EtsExecutionContext *executionCtx, EtsObject *ref1, EtsObject *ref2);

inline bool EtsReferenceNullish(EtsExecutionContext *executionCtx, EtsObject *ref);

// Comparison slowpath for value-typed references
bool EtsValueTypedEquals(EtsExecutionContext *executionCtx, EtsObject *obj1, EtsObject *obj2);

bool EtsBigIntEquality(EtsBigInt *obj1, EtsBigInt *obj2);

// Obtain owner class of method in ets frames
inline EtsClass *GetMethodOwnerClassInFrames(EtsExecutionContext *executionCtx, uint32_t depth);

// Compute typeof
EtsString *EtsGetTypeof(EtsExecutionContext *executionCtx, EtsObject *obj);

bool EtsGetIstrue(EtsExecutionContext *executionCtx, EtsObject *obj);

// Property access and calls for the ANI Any APIs.
EtsObject *EtsLdbyname(ManagedThread *mThread, EtsObject *thisObj, panda_file::File::StringData name);

bool EtsStbyname(ManagedThread *mThread, EtsObject *thisObj, panda_file::File::StringData name, EtsObject *value);

EtsObject *EtsLdbyidx(ManagedThread *mThread, EtsObject *thisObj, uint32_t index);

bool EtsStbyidx(ManagedThread *mThread, EtsObject *thisObj, uint32_t idx, EtsObject *value);

bool EtsStbyval(ManagedThread *mThread, EtsObject *thisObj, EtsObject *key, EtsObject *value);

EtsObject *EtsLdbyval(ManagedThread *mThread, EtsObject *thisObj, EtsObject *valObj);

bool EtsIsinstance(ManagedThread *mThread, EtsObject *lhsObj, EtsObject *rhsObj);

EtsObject *EtsCall(ManagedThread *mThread, EtsObject *funcObj, Span<VMHandle<ObjectHeader>> args);

EtsObject *EtsCallThis(ManagedThread *mThread, EtsObject *thisObj, panda_file::File::StringData name,
                       Span<VMHandle<ObjectHeader>> args);
EtsObject *EtsCallNew(ManagedThread *mThread, EtsObject *ctor, Span<VMHandle<ObjectHeader>> args);

}  // namespace ark::ets

#endif  // PANDA_PLUGINS_ETS_RUNTIME_STUBS_H
