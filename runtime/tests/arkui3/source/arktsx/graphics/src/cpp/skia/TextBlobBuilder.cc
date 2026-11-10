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

#include <iostream>
#include "SkTextBlob.h"
#include "graphics-interop.h"

static void deleteTextBlobBuilder(SkTextBlobBuilder* ptr) {
    delete ptr;
}

KNativePointer impl_TextBlobBuilder_GetFinalizer() {
    return fnPtr<SkTextBlobBuilder>(&deleteTextBlobBuilder);
}
KOALA_INTEROP_DIRECT_0(TextBlobBuilder_GetFinalizer, KNativePointer)

KNativePointer impl_TextBlobBuilder_Make() {
    return graphics_register_ptr(new SkTextBlobBuilder());
}
KOALA_INTEROP_DIRECT_0(TextBlobBuilder_Make, KNativePointer)

KNativePointer impl_TextBlobBuilder_Build(KNativePointer tbbPtr) {
    return graphics_register_ptr(graphics_ptr<SkTextBlobBuilder>(tbbPtr)->make().release());
}
KOALA_INTEROP_DIRECT_1(TextBlobBuilder_Build, KNativePointer, KNativePointer)

void impl_TextBlobBuilder_AppendRun(KNativePointer tbbPtr, KNativePointer fontPtr, KInteropBuffer glyphs,
                                    KFloat x, KFloat y, KFloat* rectFloats)
{
    int count = glyphs.length / sizeof(uint16_t);
    if (rectFloats) {
        auto rect = graphics::skrect::make(rectFloats);
        auto run = graphics_ptr<SkTextBlobBuilder>(tbbPtr)->allocRun(graphics_ref<SkFont>(fontPtr), count, x, y, &rect);
        memcpy(run.glyphs, glyphs.data, glyphs.length);
    } else {
        auto run = graphics_ptr<SkTextBlobBuilder>(tbbPtr)->allocRun(graphics_ref<SkFont>(fontPtr), count, x, y);
        memcpy(run.glyphs, glyphs.data, glyphs.length);
    }
}
KOALA_INTEROP_V6(TextBlobBuilder_AppendRun, KNativePointer, KNativePointer, KInteropBuffer, KFloat, KFloat, KFloat*)

void impl_TextBlobBuilder_AppendRunPosH(KNativePointer tbbPtr, KNativePointer fontPtr,
                                        KInteropBuffer glyphs, KInteropBuffer xs,
                                        KFloat y, KFloat* rectFloats)
{
    int count = glyphs.length / sizeof(uint16_t);
    if (rectFloats) {
        auto rect = graphics::skrect::make(rectFloats);
        auto run = graphics_ptr<SkTextBlobBuilder>(tbbPtr)->allocRunPosH(graphics_ref<SkFont>(fontPtr), count, y, &rect);
        memcpy(run.glyphs, glyphs.data, glyphs.length);
        memcpy(run.pos, xs.data, xs.length);
    } else {
        auto run = graphics_ptr<SkTextBlobBuilder>(tbbPtr)->allocRunPosH(graphics_ref<SkFont>(fontPtr), count, y);
        memcpy(run.glyphs, glyphs.data, glyphs.length);
        memcpy(run.pos, xs.data, xs.length);
    }
}
KOALA_INTEROP_V6(TextBlobBuilder_AppendRunPosH, KNativePointer, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat, KFloat*)

void impl_TextBlobBuilder_AppendRunPos(KNativePointer tbbPtr, KNativePointer fontPtr, KInteropBuffer glyphs,
                                       KInteropBuffer pos, KFloat* rectFloats)
{
    int count = glyphs.length / sizeof(uint16_t);
    if (rectFloats) {
        auto rect = graphics::skrect::make(rectFloats);
        auto run = graphics_ptr<SkTextBlobBuilder>(tbbPtr)->allocRunPos(graphics_ref<SkFont>(fontPtr), count, &rect);
        memcpy(run.glyphs, glyphs.data, glyphs.length);
        memcpy(run.pos, pos.data, pos.length);
    } else {
        auto run = graphics_ptr<SkTextBlobBuilder>(tbbPtr)->allocRunPos(graphics_ref<SkFont>(fontPtr), count);
        memcpy(run.glyphs, glyphs.data, glyphs.length);
        memcpy(run.pos, pos.data, pos.length);
    }
}
KOALA_INTEROP_V5(TextBlobBuilder_AppendRunPos, KNativePointer, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat*)

void impl_TextBlobBuilder_AppendRunRSXform(KNativePointer tbbPtr, KNativePointer fontPtr,
                                           KInteropBuffer glyphs, KFloat* xformArr) {
    int count = glyphs.length / sizeof(uint16_t);
    auto run = graphics_ptr<SkTextBlobBuilder>(tbbPtr)->allocRunRSXform(graphics_ref<SkFont>(fontPtr), count);

    memcpy(run.glyphs, glyphs.data, glyphs.length);
    memcpy(run.pos, xformArr, 4 * glyphs.length); // 4 floats per position
}
KOALA_INTEROP_V4(TextBlobBuilder_AppendRunRSXform, KNativePointer, KNativePointer, KInteropBuffer, KFloat*)
