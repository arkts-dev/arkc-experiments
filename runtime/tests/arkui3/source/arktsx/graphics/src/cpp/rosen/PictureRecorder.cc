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

// Rosen uses OH_Drawing_RecordCmdUtils as the picture recorder.
// The recording canvas is obtained via OH_Drawing_RecordCmdUtilsBeginRecording(utils, w, h, &canvas),
// and the finished command is obtained via OH_Drawing_RecordCmdUtilsFinishRecording(utils, &recordCmd).

static void deleteRecordCmdUtils(OH_Drawing_RecordCmdUtils* utils) {
    graphics_unregister_ptr(utils);
    OH_Drawing_RecordCmdUtilsDestroy(utils);
}

KNativePointer impl_PictureRecorder_Make() {
    auto* utils = OH_Drawing_RecordCmdUtilsCreate();
    return graphics_register_ptr(utils);
}
KOALA_INTEROP_DIRECT_0(PictureRecorder_Make, KNativePointer)

KNativePointer impl_PictureRecorder_GetFinalizer() {
    return fnPtr<OH_Drawing_RecordCmdUtils>(&deleteRecordCmdUtils);
}
KOALA_INTEROP_DIRECT_0(PictureRecorder_GetFinalizer, KNativePointer)

KNativePointer impl_PictureRecorder_BeginRecording(KNativePointer prPtr, KFloat left, KFloat top, KFloat right, KFloat bottom) {
    auto* utils = graphics_ptr<OH_Drawing_RecordCmdUtils>(prPtr);
    // Original: OH_Drawing_RecordCmdUtilsGetCanvas(utils) — doesn't exist
    // Fix: OH_Drawing_RecordCmdUtilsBeginRecording(utils, width, height, &canvas)
    OH_Drawing_Canvas* canvas = nullptr;
    int32_t width = static_cast<int32_t>(right - left);
    int32_t height = static_cast<int32_t>(bottom - top);
    OH_Drawing_RecordCmdUtilsBeginRecording(utils, width, height, &canvas);
    return graphics_register_ptr(canvas);
}
KOALA_INTEROP_DIRECT_5(PictureRecorder_BeginRecording, KNativePointer, KNativePointer, KFloat, KFloat, KFloat, KFloat)

KNativePointer impl_PictureRecorder_GetRecordingCanvas(KNativePointer prPtr) {
    // Original: OH_Drawing_RecordCmdUtilsGetCanvas(utils) — doesn't exist
    // There's no way to get the canvas without calling BeginRecording again.
    // Return nullptr since canvas is only obtainable via BeginRecording.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_GetRecordingCanvas, KNativePointer, KNativePointer)

KNativePointer impl_PictureRecorder_FinishRecordingAsPicture(KNativePointer prPtr) {
    auto* utils = graphics_ptr<OH_Drawing_RecordCmdUtils>(prPtr);
    // Original: OH_Drawing_RecordCmdUtilsFinish(utils) — doesn't exist
    // Fix: OH_Drawing_RecordCmdUtilsFinishRecording(utils, &recordCmd)
    OH_Drawing_RecordCmd* recordCmd = nullptr;
    OH_Drawing_RecordCmdUtilsFinishRecording(utils, &recordCmd);
    return graphics_register_ptr(recordCmd);
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_FinishRecordingAsPicture, KNativePointer, KNativePointer)

KNativePointer impl_PictureRecorder_FinishRecordingAsPictureWithCull(KNativePointer prPtr, KFloat left, KFloat top, KFloat right, KFloat bottom) {
    // Rosen does not support cull rect on finish; finish without culling.
    auto* utils = graphics_ptr<OH_Drawing_RecordCmdUtils>(prPtr);
    OH_Drawing_RecordCmd* recordCmd = nullptr;
    OH_Drawing_RecordCmdUtilsFinishRecording(utils, &recordCmd);
    return graphics_register_ptr(recordCmd);
}
KOALA_INTEROP_DIRECT_5(PictureRecorder_FinishRecordingAsPictureWithCull, KNativePointer, KNativePointer, KFloat, KFloat, KFloat, KFloat)

KNativePointer impl_PictureRecorder_FinishRecordingAsDrawable(KNativePointer prPtr) {
    // Rosen does not have a separate Drawable concept.
    // Return the RecordCmd as the drawable equivalent.
    auto* utils = graphics_ptr<OH_Drawing_RecordCmdUtils>(prPtr);
    OH_Drawing_RecordCmd* recordCmd = nullptr;
    OH_Drawing_RecordCmdUtilsFinishRecording(utils, &recordCmd);
    return graphics_register_ptr(recordCmd);
}
KOALA_INTEROP_DIRECT_1(PictureRecorder_FinishRecordingAsDrawable, KNativePointer, KNativePointer)
