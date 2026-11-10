/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include "SkRefCnt.h"

#include "common-interop.h"
#include "RefCnt.h"
#include "graphics-interop-utils.h"

void unrefSkRefCnt(SkRefCnt* p) {
    graphics_unregister_ptr(p);
    p->unref();
}

KNativePointer impl_RefCnt_getFinalizer() {
    return fnPtr<SkRefCnt>(&unrefSkRefCnt);
}
KOALA_INTEROP_DIRECT_0(RefCnt_getFinalizer, KNativePointer)
