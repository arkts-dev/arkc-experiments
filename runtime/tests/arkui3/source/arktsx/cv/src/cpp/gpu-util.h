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

#ifndef CV_GPU_UTIL_H
#define CV_GPU_UTIL_H

#ifdef KOALA_CV_NCNN
#include "net.h"

#if NCNN_VULKAN
#include "gpu.h"
#include <cstdlib>
#include <cstring>

// Best-effort Vulkan GPU enablement. The Vulkan loader is dlopen'd at runtime
// (ncnn simplevk); on a machine without libvulkan.so, create_gpu_instance()
// returns -1 and get_gpu_count() returns 0, so inference stays on CPU. Call
// before net.load_param()/load_model() so weights upload to the GPU.
//
// Vulkan can be forced off at runtime (NCNN_VULKAN=0|OFF|off): some graphs
// (e.g. Cellpose, with Gemm/Resize/GlobalAveragePool/Flatten/Unsqueeze) crash
// on the Vulkan backend, so CPU is used for those.
inline bool enableGpuIfAvailable(ncnn::Net& net) {
    const char* env = getenv("NCNN_VULKAN");
    if (env && (strcmp(env, "0") == 0 || strcmp(env, "OFF") == 0 || strcmp(env, "off") == 0)) {
        return false;
    }
    if (ncnn::create_gpu_instance() != 0) return false;
    if (ncnn::get_gpu_count() <= 0) return false;
    net.opt.use_vulkan_compute = true;
    fprintf(stderr, "[cv] ncnn Vulkan compute enabled (gpu_count=%d, device 0 by default)\n",
            ncnn::get_gpu_count());
    return true;
}

// Compile a freshly loaded model's Vulkan pipelines with one dummy forward
// pass, so the first real frame doesn't stall on glslang->SPIR-V compilation.
// Must run once after load_model(). On CPU (no Vulkan) this is a no-op.
inline void warmUpGpu(ncnn::Net& net, int width, int height, int channels) {
    if (!net.opt.use_vulkan_compute) return;
    const auto& inputNames = net.input_names();
    if (inputNames.empty()) return;
    ncnn::Mat in(width, height, channels);
    in.fill(0.5f);
    ncnn::Extractor ex = net.create_extractor();
    ex.input(inputNames[0], in);
    const auto& outputNames = net.output_names();
    for (size_t i = 0; i < outputNames.size(); i++) {
        ncnn::Mat out;
        ex.extract(outputNames[i], out);
    }
}
#else
inline bool enableGpuIfAvailable(ncnn::Net&) { return false; }
inline void warmUpGpu(ncnn::Net&, int, int, int) { }
#endif // NCNN_VULKAN

#endif // KOALA_CV_NCNN

#endif // CV_GPU_UTIL_H
