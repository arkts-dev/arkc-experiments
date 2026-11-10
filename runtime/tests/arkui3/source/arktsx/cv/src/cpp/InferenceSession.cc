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
#include "datareader.h"
#include "gpu-util.h"

// A reader that serves no bytes. Used to "load" weightless graphs on the Vulkan
// path: no layer ever reads, so the load completes trivially, while any layer
// that declares weights fails the load here instead of reading past the end of
// a fixed-size dummy buffer.
class EmptyDataReader : public ncnn::DataReader {
public:
    virtual size_t read(void* buf, size_t size) const override { (void)buf; (void)size; return 0; }
    virtual size_t reference(size_t size, const void** buf) const override { (void)size; (void)buf; return 0; }
};
#endif

// Per-session inference state. The concrete runtime is selected at build time
// via the meson `inference_backend` option; the ArkTS surface is identical.
struct InferenceSessionState {
#ifdef KOALA_CV_NCNN
    ncnn::Net net;
    ncnn::Mat inputMat;
    std::vector<unsigned char> modelData;
    bool paramLoaded = false;
    bool modelLoaded = false;
    bool useGpu = true;
#endif
};

static void deleteSession(InferenceSessionState* s) {
    delete s;
}

KNativePointer impl_InferenceSession_GetFinalizer() {
    return fnPtr<InferenceSessionState>(&deleteSession);
}
KOALA_INTEROP_DIRECT_0(InferenceSession_GetFinalizer, KNativePointer)

KNativePointer impl_InferenceSession_Create() {
    return reinterpret_cast<KNativePointer>(new InferenceSessionState());
}
KOALA_INTEROP_DIRECT_0(InferenceSession_Create, KNativePointer)

void impl_InferenceSession_SetUseGpu(KNativePointer self, KInt useGpu) {
    auto* s = reinterpret_cast<InferenceSessionState*>(self);
    if (!s) return;
#ifdef KOALA_CV_NCNN
    s->useGpu = (useGpu != 0);
#else
    (void)useGpu;
#endif
}
KOALA_INTEROP_DIRECT_V2(InferenceSession_SetUseGpu, KNativePointer, KInt)

void impl_InferenceSession_SetNumThreads(KNativePointer self, KInt numThreads) {
    auto* s = reinterpret_cast<InferenceSessionState*>(self);
    if (!s) return;
#ifdef KOALA_CV_NCNN
    // ncnn's opt.num_threads defaults to the CPU core count; a single thread is
    // bit-deterministic, which the Cellpose (and any segmentation) post-
    // processing depends on to reproduce counts across runs. Values beyond the
    // core count are clamped away too: ncnn spawns that many workers, so a
    // caller-supplied huge value can exhaust thread limits on constrained
    // devices.
    constexpr int maxInferenceThreads = 128;
    if (numThreads > 0 && numThreads <= maxInferenceThreads) s->net.opt.num_threads = numThreads;
#else
    (void)numThreads;
#endif
}
KOALA_INTEROP_DIRECT_V2(InferenceSession_SetNumThreads, KNativePointer, KInt)

void impl_InferenceSession_SetFp16(KNativePointer self, KInt useFp16) {
    auto* s = reinterpret_cast<InferenceSessionState*>(self);
    if (!s) return;
#ifdef KOALA_CV_NCNN
    // ncnn turns fp16 packed/storage/arithmetic ON by default on CPU. The
    // parity-converted aesthetic models (and any score-exact classifier) need
    // the fp32 path: fp16 arithmetic drifts sigmoid outputs by >1e-2 and packed
    // reductions across threads are not run-to-run reproducible.
    s->net.opt.use_fp16_packed = (useFp16 != 0);
    s->net.opt.use_fp16_storage = (useFp16 != 0);
    s->net.opt.use_fp16_arithmetic = (useFp16 != 0);
#else
    (void)useFp16;
#endif
}
KOALA_INTEROP_DIRECT_V2(InferenceSession_SetFp16, KNativePointer, KInt)

KInt impl_InferenceSession_LoadParam(KNativePointer self, KNativePointer data, KInt byteCount) {
    auto* s = reinterpret_cast<InferenceSessionState*>(self);
    if (!s || !data || byteCount <= 0) return -1;
#ifdef KOALA_CV_NCNN
    if (s->useGpu) enableGpuIfAvailable(s->net);
    std::string param(reinterpret_cast<const char*>(data), static_cast<size_t>(byteCount));
    const int rc = s->net.load_param_mem(param.c_str());
    if (rc == 0) s->paramLoaded = true;
    return rc;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_3(InferenceSession_LoadParam, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_InferenceSession_LoadModel(KNativePointer self, KNativePointer data, KInt byteCount) {
    auto* s = reinterpret_cast<InferenceSessionState*>(self);
    if (!s || !data || byteCount <= 0) return -1;
#ifdef KOALA_CV_NCNN
    const auto* begin = reinterpret_cast<const unsigned char*>(data);
    s->modelData.assign(begin, begin + byteCount);
    // ncnn load_model(const unsigned char*) references the memory and returns
    // bytes consumed, not an error code. The buffer is retained in modelData.
    s->net.load_model(s->modelData.data());
    s->modelLoaded = true;
    return 0;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_3(InferenceSession_LoadModel, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_InferenceSession_SetInput(KNativePointer self, KNativePointer data, KInt width, KInt height, KInt channels) {
    auto* s = reinterpret_cast<InferenceSessionState*>(self);
    if (!s || !data || width <= 0 || height <= 0 || channels <= 0) return -1;
#ifdef KOALA_CV_NCNN
    if (!s->paramLoaded) return -1;
    // ncnn's Vulkan path needs load_model() (which triggers upload_model) even
    // for weightless graphs; loadModel() is optional in the IDL, so perform the
    // empty load here before the first input. The no-bytes reader makes this
    // safe: a weighted graph fails the load with an error rather than reading
    // past a fixed buffer (the caller must then call loadModel()).
    if (!s->modelLoaded && s->net.opt.use_vulkan_compute) {
        if (s->net.load_model(EmptyDataReader()) != 0) return -1;
        s->modelLoaded = true;
    }
    const auto& inputNames = s->net.input_names();
    if (inputNames.empty()) return -1;
    ncnn::Mat in(width, height, channels);
    const size_t perChannelBytes = static_cast<size_t>(width) * height * 4u;
    const uint8_t* src = reinterpret_cast<const uint8_t*>(data);
    for (int q = 0; q < channels; q++) {
        memcpy(in.channel(q), src + q * perChannelBytes, perChannelBytes);
    }
    // Store the input Mat; run() feeds it to a fresh extractor (a reused
    // ncnn::Extractor caches computed blobs and returns stale output).
    s->inputMat = in;
    return 0;
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_5(InferenceSession_SetInput, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt)

KInt impl_InferenceSession_Run(KNativePointer self, KNativePointer output, KInt capacity) {
    auto* s = reinterpret_cast<InferenceSessionState*>(self);
    if (!s || !output) return -1;
#ifdef KOALA_CV_NCNN
    const auto& inputNames = s->net.input_names();
    const auto& outputNames = s->net.output_names();
    if (inputNames.empty() || outputNames.empty()) return -1;
    // Fresh extractor per run: a reused ncnn::Extractor caches computed blobs
    // and returns stale output (same reason the native detectors create one per
    // inference).
    ncnn::Extractor ex = s->net.create_extractor();
    if (ex.input(inputNames[0], s->inputMat) != 0) return -1;
    ncnn::Mat out;
    if (ex.extract(outputNames[0], out) != 0) return -1;
    // Copy per channel: ncnn pads the channel stride (cstep), so total()
    // overcounts. w*h*depth is the true contiguous per-channel element count.
    const int depth = (out.dims == 4) ? out.d : 1;
    const size_t perChannelBytes = static_cast<size_t>(out.w) * out.h * depth * out.elemsize;
    const size_t totalBytes = perChannelBytes * out.c;
    if (totalBytes > static_cast<size_t>(capacity)) return -1;
    uint8_t* dst = reinterpret_cast<uint8_t*>(output);
    for (int q = 0; q < out.c; q++) {
        memcpy(dst + q * perChannelBytes, out.channel(q), perChannelBytes);
    }
    return static_cast<KInt>(totalBytes);
#else
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_3(InferenceSession_Run, KInt, KNativePointer, KNativePointer, KInt)

void impl_InferenceSession_Close(KNativePointer self) {
    auto* s = reinterpret_cast<InferenceSessionState*>(self);
    if (!s) return;
#ifdef KOALA_CV_NCNN
    // Release the Net's Vulkan/CPU resources now (weights, allocators,
    // pipelines) rather than leaving them to the GC finalizer, which can run
    // after the process has begun tearing down the Vulkan device.
    s->net.clear();
#endif
}
KOALA_INTEROP_DIRECT_V1(InferenceSession_Close, KNativePointer)
