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

#include "SkData.h"
#include "SkPicture.h"
#include "SkShader.h"

#include "graphics-interop.h"
#include "graphics-interop-utils.h"
#include <stdio.h>
#include <cstdlib>

SkPicture* toSkPicture(KNativePointer ptr) {
    return graphics_ptr<SkPicture>(ptr);
}

class CustomAbortCallback: public SkPicture::AbortCallback {
public:
    CustomAbortCallback(KNativePointer data) : callback(data) {}
    bool abort() override {
        return static_cast<bool>(callback());
    }
private:
    KBooleanCallback callback;
};

static void deletePicture(SkPicture* picture) {
    graphics_unregister_ptr(picture);
    picture->unref();
}

KNativePointer impl_Picture_GetFinalizer() {
    return fnPtr<SkPicture>(&deletePicture);
}
KOALA_INTEROP_DIRECT_0(Picture_GetFinalizer, KNativePointer)

KNativePointer impl_Picture_MakeFromData(KNativePointer dataPtr) {
    auto data = graphics_ptr<SkData>(dataPtr);
    auto instance = SkPicture::MakeFromData(data).release();
    return graphics_register_ptr(instance);
}
KOALA_INTEROP_DIRECT_1(Picture_MakeFromData, KNativePointer, KNativePointer)

void impl_Picture_Playback(KNativePointer picturePtr, KNativePointer canvasPtr, KNativePointer abort) {
    SkPicture* instance = graphics_ptr<SkPicture>(picturePtr);
    auto canvas = graphics_ptr<SkCanvas>(canvasPtr);
    if (abort) {
        CustomAbortCallback abortCallback(abort);
        instance->playback(canvas, &abortCallback);
    } else {
        instance->playback(canvas, nullptr);
    }
}
KOALA_INTEROP_DIRECT_V3(Picture_Playback, KNativePointer, KNativePointer, KNativePointer)

void impl_Picture_GetCullRect(KNativePointer picturePtr, KFloat ltrbArray[4]) {
    SkPicture* instance = graphics_ptr<SkPicture>(picturePtr);
    auto cullRect = instance->cullRect();
    auto ltrb = ptr<float>(ltrbArray);

    ltrb[0] = cullRect.left();
    ltrb[1] = cullRect.top();
    ltrb[2] = cullRect.right();
    ltrb[3] = cullRect.bottom();
}
KOALA_INTEROP_V2(Picture_GetCullRect, KNativePointer, KFloat*)

KInt impl_Picture_GetUniqueId(KNativePointer picturePtr) {
    return graphics_ptr<SkPicture>(picturePtr)->uniqueID();
}
KOALA_INTEROP_DIRECT_1(Picture_GetUniqueId, KInt, KNativePointer)

KNativePointer impl_Picture_SerializeToData(KNativePointer picturePtr) {
    return graphics_register_refptr(graphics_ptr<SkPicture>(picturePtr)->serialize().release());
}
KOALA_INTEROP_DIRECT_1(Picture_SerializeToData, KNativePointer, KNativePointer)

KNativePointer impl_Picture_MakePlaceholder(KFloat rectBuf[4]) {
    auto rect = graphics::skrect::make(rectBuf);
    auto instance = SkPicture::MakePlaceholder(rect).release();
    return graphics_register_ptr(instance);
}
KOALA_INTEROP_1(Picture_MakePlaceholder, KNativePointer, KFloat*)

KInt impl_Picture_GetApproximateOpCount(KNativePointer picturePtr) {
    return graphics_ptr<SkPicture>(picturePtr)->approximateOpCount(true);
}
KOALA_INTEROP_DIRECT_1(Picture_GetApproximateOpCount, KInt, KNativePointer)

KInt impl_Picture_GetApproximateBytesUsed(KNativePointer picturePtr) {
    return static_cast<KInt>(graphics_ptr<SkPicture>(picturePtr)->approximateBytesUsed());
}
KOALA_INTEROP_DIRECT_1(Picture_GetApproximateBytesUsed, KInt, KNativePointer)

KNativePointer impl_Picture_MakeShader(KNativePointer picturePtr, KInt tmxValue, KInt tmyValue,
                                                 KInt filterModeValue, KFloat localMatrixArr[9], KFloat tile[4]) {
    SkPicture* instance = graphics_ptr<SkPicture>(picturePtr);
    auto tmx = static_cast<SkTileMode>(tmxValue);
    auto tmy = static_cast<SkTileMode>(tmyValue);
    auto filterMode = static_cast<SkFilterMode>(filterModeValue);
    auto localMatrix = graphicsMatrix(localMatrixArr);

    SkShader* shader;
    if (tile) {
        SkRect tileRect = SkRect::MakeLTRB(tile[0], tile[2], tile[3], tile[1]);
        shader = instance->makeShader(tmx, tmy, filterMode, localMatrix.get(), &tileRect).release();
    } else {
        shader = instance->makeShader(tmx, tmy, filterMode, localMatrix.get(), nullptr).release();
    }
    return graphics_register_refptr(shader);
}
KOALA_INTEROP_6(Picture_MakeShader, KNativePointer, KNativePointer, KInt, KInt, KInt, KFloat*, KFloat*)