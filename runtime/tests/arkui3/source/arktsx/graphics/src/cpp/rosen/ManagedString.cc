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

#include "rosen-interop.h"

static void deleteManagedString(std::string* s) {
    graphics_unregister_ptr(s);
    delete s;
}

KNativePointer impl_ManagedString_GetFinalizer() {
    return fnPtr<std::string>(&deleteManagedString);
}
KOALA_INTEROP_DIRECT_0(ManagedString_GetFinalizer, KNativePointer)

KNativePointer impl_ManagedString_Make(const KStringPtr& text) {
    return graphics_register_ptr(new std::string(text.c_str()));
}
KOALA_INTEROP_1(ManagedString_Make, KNativePointer, KStringPtr)

KUInt impl_ManagedString__nStringSize(KNativePointer ptr) {
    auto* s = graphics_ptr<std::string>(ptr);
    return s ? static_cast<KUInt>(s->size()) : 0;
}
KOALA_INTEROP_1(ManagedString__nStringSize, KUInt, KNativePointer)

void impl_ManagedString__nStringData(KNativePointer ptr, KByte* data, KUInt size) {
    auto* s = graphics_ptr<std::string>(ptr);
    if (s && data) memcpy(data, s->data(), std::min(static_cast<KUInt>(s->size()), size));
}
KOALA_INTEROP_V3(ManagedString__nStringData, KNativePointer, KByte*, KUInt)

void impl_ManagedString_Insert(KNativePointer ptr, KUInt offset, const KStringPtr& text) {
    auto* s = graphics_ptr<std::string>(ptr);
    if (s) s->insert(offset, text.c_str());
}
KOALA_INTEROP_V3(ManagedString_Insert, KNativePointer, KUInt, KStringPtr)

void impl_ManagedString_Append(KNativePointer ptr, const KStringPtr& text) {
    auto* s = graphics_ptr<std::string>(ptr);
    if (s) *s += text.c_str();
}
KOALA_INTEROP_V2(ManagedString_Append, KNativePointer, KStringPtr)

void impl_ManagedString_RemoveSuffix(KNativePointer ptr, KUInt from) {
    auto* s = graphics_ptr<std::string>(ptr);
    if (s && from < s->size()) s->erase(from);
}
KOALA_INTEROP_V2(ManagedString_RemoveSuffix, KNativePointer, KUInt)

void impl_ManagedString_Remove(KNativePointer ptr, KUInt from, KUInt length) {
    auto* s = graphics_ptr<std::string>(ptr);
    if (s && from < s->size()) s->erase(from, length);
}
KOALA_INTEROP_V3(ManagedString_Remove, KNativePointer, KUInt, KUInt)

KNativePointer impl_ManagedString_Bytes(KNativePointer ptr) {
    auto* s = graphics_ptr<std::string>(ptr);
    return s ? reinterpret_cast<KNativePointer>(s->data()) : nullptr;
}
KOALA_INTEROP_1(ManagedString_Bytes, KNativePointer, KNativePointer)
