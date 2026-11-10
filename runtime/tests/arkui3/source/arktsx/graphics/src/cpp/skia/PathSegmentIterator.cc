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

#include "SkPath.h"
#include "common-interop.h"
#include "graphics-interop.h"


static void deletePathSegmentIterator(SkPath::Iter* iter) {
    graphics_unregister_ptr(iter);
    delete iter;
}

KNativePointer impl_PathSegmentIterator_GetFinalizer() {
    return fnPtr<SkPath::Iter>(&deletePathSegmentIterator);
}
KOALA_INTEROP_DIRECT_0(PathSegmentIterator_GetFinalizer, KNativePointer)

KNativePointer impl_PathSegmentIterator_Make(KNativePointer pathPtr, KBoolean forceClose) {
    return graphics_register_ptr(new SkPath::Iter(graphics_ref<SkPath>(pathPtr), forceClose));
}
KOALA_INTEROP_DIRECT_2(PathSegmentIterator_Make, KNativePointer, KNativePointer, KBoolean)

void impl_PathSegmentIterator_Next(KNativePointer iterPtr, KFloat pathSegmentData[11]) {
    auto instance = graphics_ptr<SkPath::Iter>(iterPtr);
    auto verb = instance->next(reinterpret_cast<SkPoint*>(pathSegmentData + 1));

    if (verb == SkPath::Verb::kConic_Verb) {
        pathSegmentData[9] = instance->conicWeight();
    }

    pathSegmentData[0]  = static_cast<KFloat>(verb);
    pathSegmentData[10] = instance->isCloseLine();
}
KOALA_INTEROP_V2(PathSegmentIterator_Next, KNativePointer, KFloat*)

KBoolean impl_PathSegmentIterator_IsClosedContour(KNativePointer iterPtr) {
    return graphics_ptr<SkPath::Iter>(iterPtr)->isClosedContour();
}
KOALA_INTEROP_DIRECT_1(PathSegmentIterator_IsClosedContour, KBoolean, KNativePointer)