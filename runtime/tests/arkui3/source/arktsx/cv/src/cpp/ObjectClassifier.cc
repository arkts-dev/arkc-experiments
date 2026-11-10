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
#include <cfloat>
#include <string>
#endif

struct ObjectClassifierState {
#ifdef KOALA_CV_NCNN
    ncnn::Net net;
    std::vector<unsigned char> modelData;
    bool loaded = false;
#endif
};

static void deleteClassifier(ObjectClassifierState* s) {
    delete s;
}

KNativePointer impl_ObjectClassifier_GetFinalizer() {
    return fnPtr<ObjectClassifierState>(&deleteClassifier);
}
KOALA_INTEROP_DIRECT_0(ObjectClassifier_GetFinalizer, KNativePointer)

KNativePointer impl_ObjectClassifier_Create() {
    return reinterpret_cast<KNativePointer>(new ObjectClassifierState());
}
KOALA_INTEROP_DIRECT_0(ObjectClassifier_Create, KNativePointer)

KInt impl_ObjectClassifier_Load(KNativePointer self, KNativePointer paramData, KInt paramLen,
                               KNativePointer binData, KInt binLen) {
    auto* s = reinterpret_cast<ObjectClassifierState*>(self);
    if (!s || !paramData || !binData || paramLen <= 0 || binLen <= 0) return -1;
#ifdef KOALA_CV_NCNN
    enableGpuIfAvailable(s->net);
    // Disable lightmode weight repacking (see GazeDetector.cc): with lightmode
    // the first inference repacks and caches weights, and subsequent extract()
    // calls on a fresh extractor return stale output.
    s->net.opt.lightmode = false;
    s->net.opt.use_packing_layout = false;
    std::string param(reinterpret_cast<const char*>(paramData), static_cast<size_t>(paramLen));
    if (s->net.load_param_mem(param.c_str()) != 0) return -1;
    s->modelData.assign(reinterpret_cast<const unsigned char*>(binData),
                        reinterpret_cast<const unsigned char*>(binData) + binLen);
    s->net.load_model(s->modelData.data());
    warmUpGpu(s->net, 224, 224, 3);
    s->loaded = true;
    return 0;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_5(ObjectClassifier_Load, KInt, KNativePointer, KNativePointer, KInt, KNativePointer, KInt)

KInt impl_ObjectClassifier_Classify(KNativePointer self, KNativePointer rgbaData, KInt width, KInt height) {
    auto* s = reinterpret_cast<ObjectClassifierState*>(self);
    if (!s || !rgbaData || width <= 0 || height <= 0) return -1;
#ifdef KOALA_CV_NCNN
    if (!s->loaded) return -1;

    const uint8_t* rgba = reinterpret_cast<const uint8_t*>(rgbaData);
    // MobileNetV2 (caffe, ImageNet-1k): RGBA -> BGR (drop alpha), resize to 224x224,
    // then Caffe mean subtraction + scale (not [-1,1]).
    ncnn::Mat in = ncnn::Mat::from_pixels_resize(rgba, ncnn::Mat::PIXEL_RGBA2BGR, width, height, 224, 224);
    const float meanVals[3] = {103.94f, 116.78f, 123.68f};
    const float normVals[3] = {0.017f, 0.017f, 0.017f};
    in.substract_mean_normalize(meanVals, normVals);

    // Fresh extractor per classify: a reused Extractor caches computed blobs
    // and returns the first frame's activations (see ScrfdDetector.cc).
    ncnn::Extractor ex = s->net.create_extractor();
    ex.input("data", in);
    ncnn::Mat out;
    if (ex.extract("output", out) != 0) return -1;

    const float* scores = reinterpret_cast<const float*>(out.data);
    // out.total() includes cstep padding; use the true element count instead.
    const int count = out.w * out.h * out.c;
    int classIndex = 0;
    float maxScore = -FLT_MAX;
    for (int i = 0; i < count; i++) {
        if (scores[i] > maxScore) {
            maxScore = scores[i];
            classIndex = i;
        }
    }
    return classIndex;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_4(ObjectClassifier_Classify, KInt, KNativePointer, KNativePointer, KInt, KInt)

void impl_ObjectClassifier_Close(KNativePointer self) {
    auto* s = reinterpret_cast<ObjectClassifierState*>(self);
    if (!s) return;
#ifdef KOALA_CV_NCNN
    // Release the Net's Vulkan/CPU resources now (weights, allocators,
    // pipelines) rather than leaving them to the GC finalizer, which can run
    // after the process has begun tearing down the Vulkan device.
    s->net.clear();
    s->loaded = false;
#endif
}
KOALA_INTEROP_DIRECT_V1(ObjectClassifier_Close, KNativePointer)
