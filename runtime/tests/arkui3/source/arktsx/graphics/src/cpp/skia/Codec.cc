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

#include "graphics-interop.h"
#include "SkBitmap.h"
#include "SkCodec.h"
#include "SkData.h"

typedef std::vector<SkCodec::FrameInfo> FrameVector;

static void deleteCodec(SkCodec* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_Codec_GetFinalizer() {
    return fnPtr<SkCodec>(&deleteCodec);
}
KOALA_INTEROP_DIRECT_0(Codec_GetFinalizer, KNativePointer)

KNativePointer impl_Codec_MakeFromData(KNativePointer dataPtr) {
    auto data = graphics_ptr<SkData>(dataPtr);
    auto instance = SkCodec::MakeFromData(sk_ref_sp(data));
    return graphics_register_ptr(instance.release());
}
KOALA_INTEROP_DIRECT_1(Codec_MakeFromData, KNativePointer, KNativePointer)

void impl_Codec_GetImageInfo(KNativePointer codecPtr, KInt imageInfoResult[6]) {
    auto instance = graphics_ptr<SkCodec>(codecPtr);
    auto imageInfo = instance->getInfo();
    graphics::ImageInfo::writeImageInfoForInterop(imageInfo, imageInfoResult);
}
KOALA_INTEROP_V2(Codec_GetImageInfo, KNativePointer, KInt*)

void impl_Codec_GetSize(KNativePointer codecPtr, KInt packed[2]) {
    graphics::packISize(graphics_ptr<SkCodec>(codecPtr)->dimensions(), packed);
}
KOALA_INTEROP_V2(Codec_GetSize, KNativePointer, KInt*)

KInt impl_Codec_GetEncodedOrigin(KNativePointer codecPtr) {
    return static_cast<KInt>(graphics_ptr<SkCodec>(codecPtr)->getOrigin());
}
KOALA_INTEROP_DIRECT_1(Codec_GetEncodedOrigin, KInt, KNativePointer)

KInt impl_Codec_GetEncodedImageFormat(KNativePointer codecPtr) {
    return static_cast<KInt>(graphics_ptr<SkCodec>(codecPtr)->getEncodedFormat());
}
KOALA_INTEROP_DIRECT_1(Codec_GetEncodedImageFormat, KInt, KNativePointer)

void impl_Codec_ReadPixels(KNativePointer codecPtr, KNativePointer bitmapPtr, KInt frame, KInt priorFrame) {
    auto instance = graphics_ptr<SkCodec>(codecPtr);
    auto bitmap = graphics_ptr<SkBitmap>(bitmapPtr);

    SkCodec::Options opts;
    opts.fFrameIndex = frame;
    opts.fPriorFrame = priorFrame;
    instance->getPixels(bitmap->info(), bitmap->getPixels(), bitmap->rowBytes(), &opts);
}
KOALA_INTEROP_DIRECT_V4(Codec_ReadPixels, KNativePointer, KNativePointer, KInt, KInt)

KInt impl_Codec_GetFrameCount(KNativePointer codecPtr) {
    return graphics_ptr<SkCodec>(codecPtr)->getFrameCount();
}
KOALA_INTEROP_DIRECT_1(Codec_GetFrameCount, KInt, KNativePointer)

KNativePointer impl_Codec_GetFrameInfo(KNativePointer codecPtr, KInt frame) {
    auto *info = new SkCodec::FrameInfo();
    graphics_ptr<SkCodec>(codecPtr)->getFrameInfo(frame, info);
    return graphics_register_ptr(info);
}
KOALA_INTEROP_DIRECT_2(Codec_GetFrameInfo, KNativePointer, KNativePointer, KInt)

KNativePointer impl_Codec_GetFramesInfo(KNativePointer codecPtr) {
    auto* infos = new FrameVector { graphics_ptr<SkCodec>(codecPtr)->getFrameInfo() };
    return graphics_register_ptr(infos);
}
KOALA_INTEROP_1(Codec_GetFramesInfo, KNativePointer, KNativePointer)

void impl_Codec_FramesInfo_Delete(KNativePointer framesPtr) {
    auto* vec = graphics_ptr<FrameVector>(framesPtr);
    graphics_unregister_ptr(vec);
    delete vec;
}
KOALA_INTEROP_V1(Codec_FramesInfo_Delete, KNativePointer)

KInt impl_Codec_FramesInfo_GetSize(KNativePointer framesPtr) {
    auto* infos = graphics_ptr<FrameVector>(framesPtr);
    return static_cast<KInt>(infos->size());
}
KOALA_INTEROP_1(Codec_FramesInfo_GetSize, KInt, KNativePointer)

KNativePointer impl_Codec_FramesInfo_GetInfo(KNativePointer framesPtr,  KInt index) {
    auto* infos = graphics_ptr<FrameVector>(framesPtr);
    auto* info = new SkCodec::FrameInfo{ (*infos)[index] };
    return graphics_register_ptr(info);
}
KOALA_INTEROP_2(Codec_FramesInfo_GetInfo, KNativePointer, KNativePointer, KInt)

KInt impl_Codec_GetRepetitionCount(KNativePointer codecPtr) {
    return graphics_ptr<SkCodec>(codecPtr)->getRepetitionCount();
}
KOALA_INTEROP_DIRECT_1(Codec_GetRepetitionCount, KInt, KNativePointer)
