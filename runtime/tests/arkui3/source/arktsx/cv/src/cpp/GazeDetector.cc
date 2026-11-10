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
#include <cmath>
#include <algorithm>
#endif

struct GazeDetectorState {
#ifdef KOALA_CV_NCNN
    ncnn::Net net;
    std::vector<unsigned char> modelData;
    bool loaded = false;
#endif
};

#ifdef KOALA_CV_NCNN

// ---- Model-specific constants. MUST match the exported model. --------------
// Matches the shipped L2CS-Net ResNet50 (Gaze360) ncnn model:
//   - square RGB face crop resized to kInputSize
//   - ImageNet mean/std normalization
//   - two softmax-over-bins heads (90 bins x 4deg over [-180, 180])
static const int kInputSize = 448;
static const int kBinCount = 90;         // L2CS bin count (ignored for regression)
static const float kBinWidth = 4.0f;     // degrees per bin
static const float kMinAngle = -180.0f;  // angle of bin 0

// Decode a softmax-over-bins head into an angle in degrees. Also reports the
// peak softmax probability as a confidence in [0,1], normalized so a uniform
// distribution (pure guess) maps to 0 and a delta function maps to 1.
static float decodeAngle(const float* logits, int bins, float* outConfidence) {
    float maxLogit = -FLT_MAX;
    for (int i = 0; i < bins; i++) maxLogit = std::max(maxLogit, logits[i]);
    float sum = 0.0f;
    float acc = 0.0f;
    float peak = 0.0f;
    for (int i = 0; i < bins; i++) {
        const float p = std::exp(logits[i] - maxLogit);
        sum += p;
        acc += p * (i * kBinWidth + kMinAngle);
        peak = std::max(peak, p);
    }
    if (outConfidence != nullptr) {
        const float uniform = 1.0f / bins;
        *outConfidence = (sum > 0.0f) ? std::max(0.0f, (peak / sum - uniform) / (1.0f - uniform)) : 0.0f;
    }
    return sum > 0.0f ? acc / sum : 0.0f;
}

#endif // KOALA_CV_NCNN

static void deleteDetector(GazeDetectorState* s) {
    delete s;
}

KNativePointer impl_GazeDetector_GetFinalizer() {
    return fnPtr<GazeDetectorState>(&deleteDetector);
}
KOALA_INTEROP_DIRECT_0(GazeDetector_GetFinalizer, KNativePointer)

KNativePointer impl_GazeDetector_Create() {
    return reinterpret_cast<KNativePointer>(new GazeDetectorState());
}
KOALA_INTEROP_DIRECT_0(GazeDetector_Create, KNativePointer)

KInt impl_GazeDetector_Load(KNativePointer self, KNativePointer paramData, KInt paramLen,
                            KNativePointer binData, KInt binLen) {
    auto* s = reinterpret_cast<GazeDetectorState*>(self);
    if (!s || !paramData || !binData || paramLen <= 0 || binLen <= 0) return -1;
#ifdef KOALA_CV_NCNN
    enableGpuIfAvailable(s->net);
    // Disable lightmode weight repacking (see ScrfdDetector.cc): with lightmode
    // the first inference repacks and caches weights, and subsequent extract()
    // calls on a fresh extractor return stale output.
    s->net.opt.lightmode = false;
    s->net.opt.use_packing_layout = false;
    std::string param(reinterpret_cast<const char*>(paramData), static_cast<size_t>(paramLen));
    if (s->net.load_param_mem(param.c_str()) != 0) return -1;
    s->modelData.assign(reinterpret_cast<const unsigned char*>(binData),
                        reinterpret_cast<const unsigned char*>(binData) + binLen);
    s->net.load_model(s->modelData.data());
    warmUpGpu(s->net, kInputSize, kInputSize, 3);
    s->loaded = true;
    return 0;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_5(GazeDetector_Load, KInt, KNativePointer, KNativePointer, KInt, KNativePointer, KInt)

KInt impl_GazeDetector_Estimate(KNativePointer self, KNativePointer pixelData, KInt width, KInt height, KInt channels,
                                KInt faceX, KInt faceY, KInt faceW, KInt faceH, KNativePointer outGaze) {
    auto* s = reinterpret_cast<GazeDetectorState*>(self);
    if (!s || !pixelData || width <= 0 || height <= 0 || !outGaze) return -1;
#ifdef KOALA_CV_NCNN
    if (!s->loaded) return -1;

    const uint8_t* pixels = reinterpret_cast<const uint8_t*>(pixelData);
    // The camera delivers RGBA (R,G,B,A byte order); convert to RGB for the model.
    const int pixelType = (channels == 4) ? ncnn::Mat::PIXEL_RGBA2RGB : ncnn::Mat::PIXEL_RGB;

    // Crop the exact face box and resize to the square model input. The aspect
    // distortion matches the L2CS training pipeline (raw face box resized to a
    // square); a loose margin crop puts the model out of distribution and drops
    // its softmax confidence, making the output effectively random.
    int x0 = std::max(0, std::min(static_cast<int>(faceX), width));
    int y0 = std::max(0, std::min(static_cast<int>(faceY), height));
    int x1 = std::max(0, std::min(static_cast<int>(faceX + faceW), width));
    int y1 = std::max(0, std::min(static_cast<int>(faceY + faceH), height));
    const int cw = x1 - x0;
    const int ch = y1 - y0;
    if (cw <= 0 || ch <= 0) return -1;

    ncnn::Mat in = ncnn::Mat::from_pixels_roi_resize(pixels, pixelType, width, height,
                                                     x0, y0, cw, ch, kInputSize, kInputSize);

    // ImageNet normalization: (x/255 - mean) / std, in ncnn's pixel-space form.
    const float meanVals[3] = {0.485f * 255.0f, 0.456f * 255.0f, 0.406f * 255.0f};
    const float normVals[3] = {1.0f / (0.229f * 255.0f), 1.0f / (0.224f * 255.0f), 1.0f / (0.225f * 255.0f)};
    in.substract_mean_normalize(meanVals, normVals);

    // Fresh extractor per estimate: a copy-constructed Extractor (e.g. kept on
    // the heap and reused) is broken and returns -1 on extract, so create one
    // locally each call like ScrfdDetector does.
    ncnn::Extractor ex = s->net.create_extractor();
    const auto& inputNames = s->net.input_names();
    if (inputNames.empty()) return -1;
    ex.input(inputNames[0], in);

    const auto& outputNames = s->net.output_names();
    float pitch = 0.0f;
    float yaw = 0.0f;
    float confidence = 0.0f;
    if (outputNames.size() >= 2) {
        // L2CS-Net: two softmax-over-bins heads. Output 0 is pitch, output 1 is
        // yaw (verified against the PyTorch model; the fc_yaw_gaze/fc_pitch_gaze
        // layer names are swapped upstream).
        ncnn::Mat pitchOut, yawOut;
        int r0 = ex.extract(outputNames[0], pitchOut);
        int r1 = ex.extract(outputNames[1], yawOut);
        if (r0 != 0 || r1 != 0) return -1;
        const int bins = pitchOut.w * pitchOut.h * pitchOut.c;
        if (bins <= 0) return -1;
        float confPitch = 0.0f;
        float confYaw = 0.0f;
        pitch = decodeAngle(reinterpret_cast<const float*>(pitchOut.data), bins, &confPitch);
        yaw = decodeAngle(reinterpret_cast<const float*>(yawOut.data), bins, &confYaw);
        confidence = std::min(confPitch, confYaw);
    } else if (outputNames.size() == 1) {
        // Regression variant: single [pitch, yaw] output (no softmax confidence).
        ncnn::Mat out;
        if (ex.extract(outputNames[0], out) != 0) return -1;
        const int n = out.w * out.h * out.c;
        if (n < 2) return -1;
        const float* v = reinterpret_cast<const float*>(out.data);
        pitch = v[0];
        yaw = v[1];
    } else {
        return -1;
    }

    float* dst = reinterpret_cast<float*>(outGaze);
    dst[0] = pitch;
    dst[1] = yaw;
    dst[2] = confidence;
    return 0;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_10(GazeDetector_Estimate, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt, KInt, KNativePointer)

void impl_GazeDetector_Close(KNativePointer self) {
    auto* s = reinterpret_cast<GazeDetectorState*>(self);
    if (!s) return;
#ifdef KOALA_CV_NCNN
    // Release the Net's Vulkan/CPU resources now (weights, allocators,
    // pipelines) rather than leaving them to the GC finalizer, which can run
    // after the process has begun tearing down the Vulkan device.
    s->net.clear();
    s->loaded = false;
#endif
}
KOALA_INTEROP_DIRECT_V1(GazeDetector_Close, KNativePointer)
