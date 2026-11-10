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
#ifdef KOALA_OHOS
#include <hilog/log.h>
#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "CVNative"
#endif

#ifdef KOALA_CV_NCNN
#include "net.h"
#include "gpu-util.h"
#include <cmath>
#include <algorithm>
#include <chrono>
#endif

// One detected face: axis-aligned box + 5 landmarks (l/r eye, nose, l/r mouth).
struct ScrfdFace {
    float x, y, w, h, prob;
    float lm[5][2];
};

struct ScrfdDetectorState {
#ifdef KOALA_CV_NCNN
    ncnn::Net net;
    std::vector<unsigned char> modelData;
    bool loaded = false;
    std::vector<ScrfdFace> faces;
    // Reused across Detect() calls to avoid per-frame allocations.
    std::vector<ScrfdFace> proposals;
    std::vector<int> picked;
    std::vector<float> areas;
    // Perf breakdown accumulators for the periodic SCRFD log: preprocess =
    // pixel conversion/resize/pad/normalize, inference = ncnn extract (the
    // network itself), postprocess = proposals + NMS. Logged every 60
    // detects. Instance state — Detect runs on one inference worker per
    // detector, so plain fields need no locking.
    int detectCount = 0;
    double preprocessMs = 0.0, inferenceMs = 0.0, postprocessMs = 0.0;
#endif
};

#ifdef KOALA_CV_NCNN

static const int kTargetSize = 320;
static const float kProbThreshold = 0.5f;
static const float kNmsThreshold = 0.45f;

// Two anchors per stride: ratios=[1.0], scales=[1.0, 2.0]. Centered at origin.
static void generateAnchors(int baseSize, float anchors[8]) {
    for (int j = 0; j < 2; j++) {
        const float half = baseSize * (j == 0 ? 0.5f : 1.0f);
        anchors[j * 4 + 0] = -half;
        anchors[j * 4 + 1] = -half;
        anchors[j * 4 + 2] = half;
        anchors[j * 4 + 3] = half;
    }
}

static void generateProposals(int featStride, const ncnn::Mat& score, const ncnn::Mat& bbox,
                              const ncnn::Mat& kps, const float anchors[8],
                              std::vector<ScrfdFace>& out) {
    const int w = score.w;
    const int h = score.h;
    const int numAnchors = 2;
    const bool hasKps = !kps.empty();

    for (int q = 0; q < numAnchors; q++) {
        const float* a = anchors + q * 4;
        const float anchorW = a[2] - a[0];
        const float anchorH = a[3] - a[1];

        for (int i = 0; i < h; i++) {
            const float anchorY = a[1] + i * featStride;
            for (int j = 0; j < w; j++) {
                const float anchorX = a[0] + j * featStride;
                const int index = i * w + j;
                const float prob = score.channel(q)[index];
                if (prob < kProbThreshold) continue;

                const float cx = anchorX + anchorW * 0.5f;
                const float cy = anchorY + anchorH * 0.5f;
                const float dx = bbox.channel(q * 4 + 0)[index] * featStride;
                const float dy = bbox.channel(q * 4 + 1)[index] * featStride;
                const float dw = bbox.channel(q * 4 + 2)[index] * featStride;
                const float dh = bbox.channel(q * 4 + 3)[index] * featStride;

                ScrfdFace f;
                f.x = cx - dx;
                f.y = cy - dy;
                f.w = (cx + dw) - (cx - dx) + 1;
                f.h = (cy + dh) - (cy - dy) + 1;
                f.prob = prob;

                if (hasKps) {
                    for (int k = 0; k < 5; k++) {
                        f.lm[k][0] = cx + kps.channel(q * 10 + k * 2 + 0)[index] * featStride;
                        f.lm[k][1] = cy + kps.channel(q * 10 + k * 2 + 1)[index] * featStride;
                    }
                }
                out.push_back(f);
            }
        }
    }
}

static void runStride(ncnn::Extractor& ex, int baseSize, int featStride, const char* scoreName,
                      const char* bboxName, const char* kpsName, bool hasKps,
                      std::vector<ScrfdFace>& out) {
    ncnn::Mat scoreBlob, bboxBlob, kpsBlob;
    ex.extract(scoreName, scoreBlob);
    ex.extract(bboxName, bboxBlob);
    if (hasKps) ex.extract(kpsName, kpsBlob);

    float anchors[8];
    generateAnchors(baseSize, anchors);
    generateProposals(featStride, scoreBlob, bboxBlob, kpsBlob, anchors, out);
}

#endif // KOALA_CV_NCNN

static void deleteDetector(ScrfdDetectorState* s) { delete s; }

KNativePointer impl_ScrfdDetector_GetFinalizer() {
    return fnPtr<ScrfdDetectorState>(&deleteDetector);
}
KOALA_INTEROP_DIRECT_0(ScrfdDetector_GetFinalizer, KNativePointer)

KNativePointer impl_ScrfdDetector_Create() {
    return reinterpret_cast<KNativePointer>(new ScrfdDetectorState());
}
KOALA_INTEROP_DIRECT_0(ScrfdDetector_Create, KNativePointer)

KInt impl_ScrfdDetector_Load(KNativePointer self, KNativePointer paramData, KInt paramLen,
                             KNativePointer binData, KInt binLen) {
    auto* s = reinterpret_cast<ScrfdDetectorState*>(self);
    if (!s || !paramData || !binData || paramLen <= 0 || binLen <= 0) return -1;
#ifdef KOALA_CV_NCNN
    {
        // One-line GPU status so on-device inference backend is verifiable:
        // ncnn Vulkan (via enableGpuIfAvailable) or CPU fallback.
        const bool gpu = enableGpuIfAvailable(s->net);
#ifdef KOALA_OHOS
        OH_LOG_INFO(LOG_APP, "SCRFD inference on %{public}s", gpu ? "GPU (Vulkan)" : "CPU");
#else
        fprintf(stderr, "[CVNative] SCRFD inference on %s\n", gpu ? "GPU (Vulkan)" : "CPU");
#endif
    }
    std::string param(reinterpret_cast<const char*>(paramData), static_cast<size_t>(paramLen));
    if (s->net.load_param_mem(param.c_str()) != 0) return -1;
    s->modelData.assign(reinterpret_cast<const unsigned char*>(binData),
                        reinterpret_cast<const unsigned char*>(binData) + binLen);
    s->net.load_model(s->modelData.data());
    warmUpGpu(s->net, kTargetSize, kTargetSize, 3);
    s->loaded = true;
    return 0;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_5(ScrfdDetector_Load, KInt, KNativePointer, KNativePointer, KInt, KNativePointer, KInt)

KInt impl_ScrfdDetector_Detect(KNativePointer self, KNativePointer pixelData, KInt width, KInt height, KInt channels,
                               KNativePointer outFaces, KInt maxFaces) {
    auto* s = reinterpret_cast<ScrfdDetectorState*>(self);
    if (!s || !pixelData || width <= 0 || height <= 0 || !outFaces || maxFaces <= 0) return -1;
#ifdef KOALA_CV_NCNN
    if (!s->loaded) return -1;
    s->faces.clear();

    const uint8_t* pixels = reinterpret_cast<const uint8_t*>(pixelData);
    // The camera delivers RGBA (R,G,B,A byte order); convert to RGB for the model.
    const int pixelType = (channels == 4) ? ncnn::Mat::PIXEL_RGBA2RGB : ncnn::Mat::PIXEL_RGB;

    int w = width;
    int h = height;
    float scale = 1.0f;
    if (w > h) {
        scale = static_cast<float>(kTargetSize) / w;
        w = kTargetSize;
        h = static_cast<int>(h * scale);
    } else {
        scale = static_cast<float>(kTargetSize) / h;
        h = kTargetSize;
        w = static_cast<int>(w * scale);
    }

    const auto t0 = std::chrono::steady_clock::now();
    ncnn::Mat in = ncnn::Mat::from_pixels_resize(pixels, pixelType, width, height, w, h);

    const int wpad = (w + 31) / 32 * 32 - w;
    const int hpad = (h + 31) / 32 * 32 - h;
    ncnn::Mat inPad;
    ncnn::copy_make_border(in, inPad, hpad / 2, hpad - hpad / 2, wpad / 2, wpad - wpad / 2,
                           ncnn::BORDER_CONSTANT, 0.f);
    const float meanVals[3] = {127.5f, 127.5f, 127.5f};
    const float normVals[3] = {1 / 128.f, 1 / 128.f, 1 / 128.f};
    inPad.substract_mean_normalize(meanVals, normVals);
    const auto t1 = std::chrono::steady_clock::now();

    // Fresh extractor per detect: a reused Extractor caches computed blobs in
    // blob_mats and returns them when dims != 0 (input() does not invalidate),
    // so reuse would return the first frame's activations.
    ncnn::Extractor ex = s->net.create_extractor();
    ex.input("input.1", inPad);

    s->proposals.clear();
    runStride(ex, 16, 8, "score_8", "bbox_8", "kps_8", true, s->proposals);
    runStride(ex, 64, 16, "score_16", "bbox_16", "kps_16", true, s->proposals);
    runStride(ex, 256, 32, "score_32", "bbox_32", "kps_32", true, s->proposals);
    const auto t2 = std::chrono::steady_clock::now();

    std::sort(s->proposals.begin(), s->proposals.end(),
              [](const ScrfdFace& a, const ScrfdFace& b) { return a.prob > b.prob; });

    s->picked.clear();
    const int n = static_cast<int>(s->proposals.size());
    s->areas.resize(n);
    for (int i = 0; i < n; i++) s->areas[i] = s->proposals[i].w * s->proposals[i].h;
    for (int i = 0; i < n; i++) {
        const ScrfdFace& a = s->proposals[i];
        bool keep = true;
        for (size_t j = 0; j < s->picked.size(); j++) {
            const ScrfdFace& b = s->proposals[s->picked[j]];
            const float ix0 = std::max(a.x, b.x);
            const float iy0 = std::max(a.y, b.y);
            const float ix1 = std::min(a.x + a.w, b.x + b.w);
            const float iy1 = std::min(a.y + a.h, b.y + b.h);
            const float iw = std::max(0.0f, ix1 - ix0);
            const float ih = std::max(0.0f, iy1 - iy0);
            const float inter = iw * ih;
            const float uni = s->areas[i] + s->areas[s->picked[j]] - inter;
            if (uni > 0.0f && inter / uni > kNmsThreshold) { keep = false; break; }
        }
        if (keep) s->picked.push_back(i);
    }

    const auto t3 = std::chrono::steady_clock::now();
    s->detectCount++;
    s->preprocessMs += std::chrono::duration<double, std::milli>(t1 - t0).count();
    s->inferenceMs += std::chrono::duration<double, std::milli>(t2 - t1).count();
    s->postprocessMs += std::chrono::duration<double, std::milli>(t3 - t2).count();
    if (s->detectCount % 60 == 1) {
#ifdef KOALA_OHOS
        OH_LOG_INFO(LOG_APP, "SCRFD perf: pre=%{public}.1fms inf=%{public}.1fms post=%{public}.1fms over %{public}d",
                    s->preprocessMs / s->detectCount, s->inferenceMs / s->detectCount,
                    s->postprocessMs / s->detectCount, s->detectCount);
#else
        fprintf(stderr, "[CVNative] SCRFD perf: pre=%.1fms inf=%.1fms post=%.1fms over %d\n",
                s->preprocessMs / s->detectCount, s->inferenceMs / s->detectCount,
                s->postprocessMs / s->detectCount, s->detectCount);
#endif
    }

    const int faceCount = std::min(static_cast<int>(s->picked.size()), static_cast<int>(maxFaces));
    s->faces.resize(faceCount);
    for (int i = 0; i < faceCount; i++) {
        ScrfdFace& f = s->proposals[s->picked[i]];
        const float x0 = (f.x - wpad / 2) / scale;
        const float y0 = (f.y - hpad / 2) / scale;
        const float x1 = (f.x + f.w - wpad / 2) / scale;
        const float y1 = (f.y + f.h - hpad / 2) / scale;

        f.x = std::max(std::min(x0, static_cast<float>(width) - 1), 0.0f);
        f.y = std::max(std::min(y0, static_cast<float>(height) - 1), 0.0f);
        f.w = std::max(std::min(x1, static_cast<float>(width) - 1), 0.0f) - f.x;
        f.h = std::max(std::min(y1, static_cast<float>(height) - 1), 0.0f) - f.y;

        for (int k = 0; k < 5; k++) {
            f.lm[k][0] = std::max(std::min((f.lm[k][0] - wpad / 2) / scale, static_cast<float>(width) - 1), 0.0f);
            f.lm[k][1] = std::max(std::min((f.lm[k][1] - hpad / 2) / scale, static_cast<float>(height) - 1), 0.0f);
        }

        s->faces[i] = f;
    }

    int32_t* out = reinterpret_cast<int32_t*>(outFaces);
    for (int i = 0; i < faceCount; i++) {
        const ScrfdFace& f = s->faces[i];
        out[i * 15 + 0] = static_cast<int32_t>(f.x * 1000.0f);
        out[i * 15 + 1] = static_cast<int32_t>(f.y * 1000.0f);
        out[i * 15 + 2] = static_cast<int32_t>(f.w * 1000.0f);
        out[i * 15 + 3] = static_cast<int32_t>(f.h * 1000.0f);
        out[i * 15 + 4] = static_cast<int32_t>(f.prob * 1000000.0f);
        for (int k = 0; k < 5; k++) {
            out[i * 15 + 5 + k * 2 + 0] = static_cast<int32_t>(f.lm[k][0] * 1000.0f);
            out[i * 15 + 5 + k * 2 + 1] = static_cast<int32_t>(f.lm[k][1] * 1000.0f);
        }
    }
    return faceCount;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_7(ScrfdDetector_Detect, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt, KNativePointer, KInt)

void impl_ScrfdDetector_Close(KNativePointer self) {
    auto* s = reinterpret_cast<ScrfdDetectorState*>(self);
    if (!s) return;
#ifdef KOALA_CV_NCNN
    // Release the Net's Vulkan/CPU resources now (weights, allocators,
    // pipelines) rather than leaving them to the GC finalizer, which can run
    // after the process has begun tearing down the Vulkan device.
    s->net.clear();
    s->loaded = false;
    s->faces.clear();
#endif
}
KOALA_INTEROP_DIRECT_V1(ScrfdDetector_Close, KNativePointer)
