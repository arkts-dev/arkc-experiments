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

#include "SkDrawable.h"
#include "SkPicture.h"

#include "graphics-interop.h"
#include "RefCnt.h"
#include "graphics-interop-utils.h"

class CustomDrawable : public SkDrawable {
public:
    CustomDrawable(KNativePointer onDraw, KNativePointer onGetBounds) : _onDraw(onDraw), _onGetBounds(onGetBounds) {};

    void init(KNativePointer onDraw, KNativePointer onGetBounds) {
        _onDraw = KVoidCallback(onDraw);
        _onGetBounds = KVoidCallback(onGetBounds);
    }

    SkRect& bounds() { return _bounds; }
    SkCanvas* onDrawCanvas() { return _onDrawCanvas; }
protected:
    void onDraw(SkCanvas* canvas) override {
        _onDrawCanvas = canvas;
        _onDraw();
        _onDrawCanvas = nullptr;
    };
    SkRect onGetBounds() override {
        _onGetBounds();
        return _bounds;
    };
private:
    SkRect _bounds;
    SkCanvas* _onDrawCanvas;
    KVoidCallback _onDraw;
    KVoidCallback _onGetBounds;
};

KNativePointer impl_Drawable_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(Drawable_GetFinalizer, KNativePointer)

void impl_Drawable_Draw(KNativePointer drawablePtr, KNativePointer canvasPtr, KFloat matrixArr[9]) {
    auto matrix = graphicsMatrix(matrixArr);
    graphics_ptr<SkDrawable>(drawablePtr)->draw(graphics_ptr<SkCanvas>(canvasPtr), matrix.get());
}
KOALA_INTEROP_V3(Drawable_Draw, KNativePointer, KNativePointer, KFloat*)

KNativePointer impl_Drawable_MakePictureSnapshot(KNativePointer drawablePtr) {
    SkPicture* picture = graphics_ptr<SkDrawable>(drawablePtr)->makePictureSnapshot().release();
    return graphics_register_ptr(picture);
}
KOALA_INTEROP_DIRECT_1(Drawable_MakePictureSnapshot, KNativePointer, KNativePointer)

KInt impl_Drawable_GetGenerationId(KNativePointer drawablePtr) {
    return graphics_ptr<SkDrawable>(drawablePtr)->getGenerationID();
}
KOALA_INTEROP_DIRECT_1(Drawable_GetGenerationId, KInt, KNativePointer)

void impl_Drawable_NotifyDrawingChanged(KNativePointer drawablePtr) {
    graphics_ptr<SkDrawable>(drawablePtr)->notifyDrawingChanged();
}
KOALA_INTEROP_DIRECT_V1(Drawable_NotifyDrawingChanged, KNativePointer)

void impl_CustomDrawable_SetBounds(KNativePointer drawablePtr, KFloat rectBuf[4]) {
    auto rect = graphics::skrect::make(rectBuf);
    graphics_ptr<CustomDrawable>(drawablePtr)->bounds() = rect;
}
KOALA_INTEROP_V2(CustomDrawable_SetBounds, KNativePointer, KFloat*)

KNativePointer impl_CustomDrawable_GetOnDrawCanvas(KNativePointer drawablePtr) {
    return graphics_register_ptr(graphics_ptr<CustomDrawable>(drawablePtr)->onDrawCanvas());
}
KOALA_INTEROP_DIRECT_1(CustomDrawable_GetOnDrawCanvas, KNativePointer, KNativePointer)

KNativePointer impl_CustomDrawable_Make() {
    return graphics_register_ptr(new CustomDrawable(nullptr, nullptr));
}
KOALA_INTEROP_0(CustomDrawable_Make, KNativePointer)

void impl_CustomDrawable_Init(KNativePointer drawablePtr, KNativePointer onGetBounds, KNativePointer onDraw) {
    graphics_ptr<CustomDrawable>(drawablePtr)->init(onDraw, onGetBounds);
}
KOALA_INTEROP_V3(CustomDrawable_Init, KNativePointer, KNativePointer, KNativePointer)
