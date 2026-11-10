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
#include <cstdio>
#include <cstdlib>

// Rosen uses OH_Drawing_RecordCmd* instead of SkPicture.
// RecordCmd is an opaque recorded drawing command buffer.
// Playback is performed by calling performDrawOperationSync()
// which replays the RecordCmd onto a canvas.

OH_Drawing_RecordCmd* toRecordCmd(KNativePointer ptr) {
    return graphics_ptr<OH_Drawing_RecordCmd>(ptr);
}

// Custom abort callback wrapper for Rosen playback
class CustomAbortCallback {
public:
    CustomAbortCallback(KNativePointer data) : callback(data) {}
    bool abort() {
        return static_cast<bool>(callback());
    }
private:
    KBooleanCallback callback;
};

static void deleteRecordCmd(OH_Drawing_RecordCmd* recordCmd) {
    graphics_unregister_ptr(recordCmd);
    OH_Drawing_RecordCmdDestroy(recordCmd);
}

KNativePointer impl_Picture_GetFinalizer() {
    return fnPtr<OH_Drawing_RecordCmd>(&deleteRecordCmd);
}
KOALA_INTEROP_DIRECT_0(Picture_GetFinalizer, KNativePointer)

KNativePointer impl_Picture_MakeFromData(KNativePointer dataPtr) {
    // Rosen does not provide OH_Drawing_RecordCmdCreateFromData in all versions.
    // Return nullptr as this is not universally supported.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Picture_MakeFromData, KNativePointer, KNativePointer)

void impl_Picture_Playback(KNativePointer picturePtr, KNativePointer canvasPtr, KNativePointer abort) {
    OH_Drawing_RecordCmd* recordCmd = graphics_ptr<OH_Drawing_RecordCmd>(picturePtr);
    auto* canvas = graphics_ptr<OH_Drawing_Canvas>(canvasPtr);
    if (!recordCmd || !canvas) return;

    if (abort) {
        CustomAbortCallback abortCallback(abort);
        // Rosen does not support abort callbacks during playback.
        // Play the full record command. The abort callback is not checked.
        OH_Drawing_CanvasDrawRecordCmd(canvas, recordCmd);
    } else {
        OH_Drawing_CanvasDrawRecordCmd(canvas, recordCmd);
    }
}
KOALA_INTEROP_DIRECT_V3(Picture_Playback, KNativePointer, KNativePointer, KNativePointer)

void impl_Picture_GetCullRect(KNativePointer picturePtr, KFloat ltrbArray[4]) {
    // Rosen does not expose cull rect on RecordCmd.
    // Return zeros as a stub.
    ltrbArray[0] = 0;
    ltrbArray[1] = 0;
    ltrbArray[2] = 0;
    ltrbArray[3] = 0;
}
KOALA_INTEROP_V2(Picture_GetCullRect, KNativePointer, KFloat*)

KInt impl_Picture_GetUniqueId(KNativePointer picturePtr) {
    // Rosen does not expose unique ID on RecordCmd.
    return 0;
}
KOALA_INTEROP_DIRECT_1(Picture_GetUniqueId, KInt, KNativePointer)

KNativePointer impl_Picture_SerializeToData(KNativePointer picturePtr) {
    // Rosen does not support serialization of RecordCmd to data.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Picture_SerializeToData, KNativePointer, KNativePointer)

KNativePointer impl_Picture_MakePlaceholder(KFloat rectBuf[4]) {
    // Rosen does not support placeholder pictures.
    return nullptr;
}
KOALA_INTEROP_1(Picture_MakePlaceholder, KNativePointer, KFloat*)

KInt impl_Picture_GetApproximateOpCount(KNativePointer picturePtr) {
    // Rosen does not expose operation count on RecordCmd.
    return 0;
}
KOALA_INTEROP_DIRECT_1(Picture_GetApproximateOpCount, KInt, KNativePointer)

KInt impl_Picture_GetApproximateBytesUsed(KNativePointer picturePtr) {
    // Rosen does not expose byte size on RecordCmd.
    return 0;
}
KOALA_INTEROP_DIRECT_1(Picture_GetApproximateBytesUsed, KInt, KNativePointer)

KNativePointer impl_Picture_MakeShader(KNativePointer picturePtr, KInt tmxValue, KInt tmyValue,
                                                 KInt filterModeValue, KFloat localMatrixArr[9], KFloat tile[4]) {
    // Rosen does not support creating shaders from RecordCmd.
    return nullptr;
}
KOALA_INTEROP_6(Picture_MakeShader, KNativePointer, KNativePointer, KInt, KInt, KInt, KFloat*, KFloat*)
