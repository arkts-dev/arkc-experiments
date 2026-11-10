/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

#include "common-interop.h"
#include "graphics-interop-utils.h"

// Rosen objects are not ref-counted like Skia's SkRefCnt.
// Instead, they use OH_Drawing_*Destroy functions or simple delete.
// The finalizer here is a generic deleter for non-ref-counted Rosen objects.
// Individual Rosen object files register their own type-specific finalizers
// where appropriate (using OH_Drawing_*Destroy).

static void deleteRosenObject(void* instance) {
    // Generic finalizer: unregister from type registry and delete.
    // For Rosen OH_Drawing_* types, callers should use the specific
    // OH_Drawing_*Destroy function. This finalizer is used for
    // simple C++ objects or as a fallback.
    graphics_unregister_ptr(instance);
    delete reinterpret_cast<char*>(instance);
}

KNativePointer impl_RefCnt_getFinalizer() {
    return fnPtr(&deleteRosenObject);
}
KOALA_INTEROP_DIRECT_0(RefCnt_getFinalizer, KNativePointer)
