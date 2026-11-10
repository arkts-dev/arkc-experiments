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
#include "SkDrawable.h"
#include "SkPicture.h"
#include "SkPictureRecorder.h"

#include "graphics-interop.h"
#include "graphics-interop-utils.h"

static void deletePictureRecorder(SkPictureRecorder* pr) {
    graphics_unregister_ptr(pr);
    delete pr;
}

KNativePointer impl_PictureRecorder_Make() {
    return graphics_register_ptr(new SkPictureRecorder());
}
KOALA_INTEROP_DIRECT_0(PictureRecorder_Make, KNativePointer)

KNativePointer impl_PictureRecorder_GetFinalizer() {
    return fnPtr<SkPictureRecorder>(&deletePictureRecorder);
}
KOALA_INTEROP_DIRECT_0(PictureRecorder_GetFinalizer, KNativePointer)

KNativePointer impl_PictureRecorder_BeginRecording(KNativePointer prPtr, KFloat left, KFloat top, KFloat right, KFloat bottom) {
    auto instance = graphics_ptr<SkPictureRecorder>(prPtr);
    SkRect rect = SkRect::MakeLTRB(left, top, right, bottom);
    auto canvas = instance->beginRecording(rect, nullptr);
    return graphics_register_ptr(canvas);
}
KOALA_INTEROP_DIRECT_5(PictureRecorder_BeginRecording, KNativePointer, KNativePointer, KFloat, KFloat, KFloat, KFloat)

KNativePointer impl_PictureRecorder_GetRecordingCanvas(KNativePointer prPtr) {
    auto instance = graphics_ptr<SkPictureRecorder>(prPtr);
    auto canvas = instance->getRecordingCanvas();
    return graphics_register_ptr(canvas);
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_GetRecordingCanvas, KNativePointer, KNativePointer)

KNativePointer impl_PictureRecorder_FinishRecordingAsPicture(KNativePointer prPtr) {
    auto instance = graphics_ptr<SkPictureRecorder>(prPtr);
    SkPicture* picture = instance->finishRecordingAsPicture().release();
    return graphics_register_ptr(picture);
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_FinishRecordingAsPicture, KNativePointer, KNativePointer)

KNativePointer impl_PictureRecorder_FinishRecordingAsPictureWithCull(KNativePointer prPtr, KFloat left, KFloat top, KFloat right, KFloat bottom) {
    auto instance = graphics_ptr<SkPictureRecorder>(prPtr);
    SkRect rect = SkRect::MakeLTRB(left, top, right, bottom);
    SkPicture* picture = instance->finishRecordingAsPictureWithCull(rect).release();
    return graphics_register_ptr(picture);
}
KOALA_INTEROP_DIRECT_5(PictureRecorder_FinishRecordingAsPictureWithCull, KNativePointer, KNativePointer, KFloat, KFloat, KFloat, KFloat)

KNativePointer impl_PictureRecorder_FinishRecordingAsDrawable(KNativePointer prPtr) {
    auto instance = graphics_ptr<SkPictureRecorder>(prPtr);
    return graphics_register_ptr(instance->finishRecordingAsDrawable().release());
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_FinishRecordingAsDrawable, KNativePointer, KNativePointer)
