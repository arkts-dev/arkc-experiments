/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "cv-interop.h"

#ifdef KOALA_CV_NCNN
#include "net.h"
#include "gpu-util.h"
#include <algorithm>
#endif

struct IrisLandmarkState {
#ifdef KOALA_CV_NCNN
    ncnn::Net net;
    std::vector<unsigned char> modelData;
    bool loaded = false;
#endif
};

static void deleteIrisLandmark(IrisLandmarkState* s) {
    delete s;
}

KNativePointer impl_IrisLandmark_GetFinalizer() {
    return fnPtr<IrisLandmarkState>(&deleteIrisLandmark);
}
KOALA_INTEROP_DIRECT_0(IrisLandmark_GetFinalizer, KNativePointer)

KNativePointer impl_IrisLandmark_Create() {
    return reinterpret_cast<KNativePointer>(new IrisLandmarkState());
}
KOALA_INTEROP_DIRECT_0(IrisLandmark_Create, KNativePointer)

KInt impl_IrisLandmark_Load(KNativePointer self, KNativePointer paramData, KInt paramLen,
                            KNativePointer binData, KInt binLen) {
    auto* s = reinterpret_cast<IrisLandmarkState*>(self);
    if (!s || !paramData || !binData || paramLen <= 0 || binLen <= 0) return -1;
#ifdef KOALA_CV_NCNN
    enableGpuIfAvailable(s->net);
    s->net.opt.lightmode = false;
    s->net.opt.use_packing_layout = false;
    std::string param(reinterpret_cast<const char*>(paramData), static_cast<size_t>(paramLen));
    if (s->net.load_param_mem(param.c_str()) != 0) return -1;
    s->modelData.assign(reinterpret_cast<const unsigned char*>(binData),
                        reinterpret_cast<const unsigned char*>(binData) + binLen);
    s->net.load_model(s->modelData.data());
    warmUpGpu(s->net, 64, 64, 3);
    s->loaded = true;
    return 0;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_5(IrisLandmark_Load, KInt, KNativePointer, KNativePointer, KInt, KNativePointer, KInt)

KInt impl_IrisLandmark_Estimate(KNativePointer self, KNativePointer pixelData, KInt width, KInt height, KInt channels,
                                KInt eyeX, KInt eyeY, KInt eyeRadius, KNativePointer outIris, KInt outLen) {
    auto* s = reinterpret_cast<IrisLandmarkState*>(self);
    if (!s || !pixelData || width <= 0 || height <= 0 || !outIris || outLen < 228 * 4) return -1;
#ifdef KOALA_CV_NCNN
    if (!s->loaded) return -1;
    const uint8_t* pixels = reinterpret_cast<const uint8_t*>(pixelData);
    const int pixelType = (channels == 4) ? ncnn::Mat::PIXEL_BGRA2RGB : ncnn::Mat::PIXEL_RGB;

    // Square eye crop centered on the eye landmark, resized to the 64x64 input.
    const int x0 = std::max(0, static_cast<int>(eyeX) - static_cast<int>(eyeRadius));
    const int y0 = std::max(0, static_cast<int>(eyeY) - static_cast<int>(eyeRadius));
    const int x1 = std::min(static_cast<int>(width), static_cast<int>(eyeX) + static_cast<int>(eyeRadius));
    const int y1 = std::min(static_cast<int>(height), static_cast<int>(eyeY) + static_cast<int>(eyeRadius));
    const int cw = x1 - x0;
    const int ch = y1 - y0;
    if (cw <= 0 || ch <= 0) return -1;

    ncnn::Mat in = ncnn::Mat::from_pixels_roi_resize(pixels, pixelType, width, height, x0, y0, cw, ch, 64, 64);
    // The model was trained on [0,1] normalized input.
    const float meanVals[3] = {0.0f, 0.0f, 0.0f};
    const float normVals[3] = {1.0f / 255.0f, 1.0f / 255.0f, 1.0f / 255.0f};
    in.substract_mean_normalize(meanVals, normVals);

    ncnn::Extractor ex = s->net.create_extractor();
    const auto& inputNames = s->net.input_names();
    if (inputNames.empty()) return -1;
    ex.input(inputNames[0], in);

    const auto& outputNames = s->net.output_names();
    if (outputNames.size() < 2) return -1;
    // Output 0 is the eye contour (213 = 71 points), output 1 the iris (15 = 5 points).
    ncnn::Mat eyeOut, irisOut;
    if (ex.extract(outputNames[0], eyeOut) != 0) return -1;
    if (ex.extract(outputNames[1], irisOut) != 0) return -1;
    const int eyeN = eyeOut.w * eyeOut.h * eyeOut.c;
    const int irisN = irisOut.w * irisOut.h * irisOut.c;
    if (eyeN != 213 || irisN != 15) return -1;

    float* dst = reinterpret_cast<float*>(outIris);
    const float* ev = reinterpret_cast<const float*>(eyeOut.data);
    for (int i = 0; i < 213; i++) dst[i] = ev[i];
    const float* iv = reinterpret_cast<const float*>(irisOut.data);
    for (int i = 0; i < 15; i++) dst[213 + i] = iv[i];
    return 0;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_10(IrisLandmark_Estimate, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt, KNativePointer, KInt)

void impl_IrisLandmark_Close(KNativePointer self) {
    auto* s = reinterpret_cast<IrisLandmarkState*>(self);
    if (!s) return;
#ifdef KOALA_CV_NCNN
    // Release the Net's Vulkan/CPU resources now (weights, allocators,
    // pipelines) rather than leaving them to the GC finalizer, which can run
    // after the process has begun tearing down the Vulkan device.
    s->net.clear();
    s->loaded = false;
#endif
}
KOALA_INTEROP_DIRECT_V1(IrisLandmark_Close, KNativePointer)
