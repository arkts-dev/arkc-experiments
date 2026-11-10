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

#include "SkString.h"

#include "graphics-interop.h"

KNativePointer impl_ManagedString_GetFinalizer() {
    return fnPtr<void>(&graphics::finalizers::deleteString);
}
KOALA_INTEROP_DIRECT_0(ManagedString_GetFinalizer, KNativePointer)

KNativePointer impl_ManagedString_Make(const KStringPtr& textStr) {
    return graphics_register_ptr(new SkString(textStr.c_str()));
}
KOALA_INTEROP_1(ManagedString_Make, KNativePointer, KStringPtr)

KUInt impl_ManagedString__nStringSize(KNativePointer strPtr) {
    return graphics_ptr<SkString>(strPtr)->size();
}
KOALA_INTEROP_1(ManagedString__nStringSize, KUInt, KNativePointer)

void impl_ManagedString__nStringData(KNativePointer strPtr, KByte* bytes, KUInt size) {
    memcpy(bytes, graphics_ptr<SkString>(strPtr)->c_str(), size);
}
KOALA_INTEROP_V3(ManagedString__nStringData, KNativePointer, KByte*, KUInt)

void impl_ManagedString_Insert(KNativePointer strPtr, KUInt offset, const KStringPtr& s) {
    graphics_ptr<SkString>(strPtr)->insert(offset, s.c_str());
}
KOALA_INTEROP_V3(ManagedString_Insert, KNativePointer, KUInt, KStringPtr)

void impl_ManagedString_Append(KNativePointer strPtr, const KStringPtr& s) {
    graphics_ptr<SkString>(strPtr)->append(s.c_str());
}
KOALA_INTEROP_V2(ManagedString_Append, KNativePointer, KStringPtr)

void impl_ManagedString_RemoveSuffix(KNativePointer strPtr, KUInt from) {
    auto instance = graphics_ptr<SkString>(strPtr);
    instance->remove(from, instance->size() - from);
}
KOALA_INTEROP_V2(ManagedString_RemoveSuffix, KNativePointer, KUInt)

void impl_ManagedString_Remove(KNativePointer strPtr, KUInt from, KUInt len) {
    graphics_ptr<SkString>(strPtr)->remove(from, len);
}
KOALA_INTEROP_V3(ManagedString_Remove, KNativePointer, KUInt, KUInt)

KNativePointer impl_ManagedString_Bytes(KNativePointer strPtr) {
    return const_cast<char*>(graphics_ptr<SkString>(strPtr)->c_str());
}
KOALA_INTEROP_1(ManagedString_Bytes, KNativePointer, KNativePointer)
