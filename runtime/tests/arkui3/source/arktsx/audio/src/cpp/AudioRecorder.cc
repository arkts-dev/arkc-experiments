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

#include "audio-interop.h"

#include <mutex>
#include <atomic>
#include <vector>
#include <algorithm>
#include <cstring>
#include <condition_variable>

#ifdef KOALA_OHOS
#include <ohaudio/native_audiostreambuilder.h>
#include <ohaudio/native_audiocapturer.h>
#include <ohaudio/native_audio_manager.h>
#include <ohaudio/native_audio_routing_manager.h>
#include <hilog/log.h>

struct AudioRecorderState {
    OH_AudioStreamBuilder* builder{nullptr};
    OH_AudioCapturer*      capturer{nullptr};

    int32_t sampleRate{0};
    int32_t channels{0};

    std::unique_ptr<RingBuffer> ring;

    std::atomic<bool>    capturing{false};
    std::atomic<int64_t> framesIn{0};

    size_t hasDataThreshold{0};
    std::atomic<KVMDeferred*> hasDataDeferred{nullptr};

    std::mutex mutex;
    std::mutex waitMutex;
    std::condition_variable waitCV;

    void cleanup(bool fromDestructor = false) {
        capturing.store(false, std::memory_order_release);
        auto* d = hasDataDeferred.exchange(nullptr);
        if (d && !fromDestructor) d->resolve(d, nullptr, 0);
        else if (d) d->reject(d, "Recorder destroyed");
        waitCV.notify_all();
        if (capturer) {
            OH_AudioCapturer_Stop(capturer);
            OH_AudioCapturer_Release(capturer);
            capturer = nullptr;
        }
        if (builder) {
            OH_AudioStreamBuilder_Destroy(builder);
            builder = nullptr;
        }
        sampleRate = 0;
        channels = 0;
        if (ring) ring->reset();
    }

    ~AudioRecorderState() { cleanup(true); }
};

static int32_t onReadData(OH_AudioCapturer* /*capturer*/, void* userData,
                          void* audioData, int32_t audioDataSize) {
    auto* self = static_cast<AudioRecorderState*>(userData);
    if (!self || !self->ring) return 0;

    auto* src = static_cast<const uint8_t*>(audioData);
    self->ring->write(src, (size_t)audioDataSize);

    self->framesIn.fetch_add(
        (int64_t)(self->channels > 0 ? audioDataSize / (self->channels * sizeof(int16_t)) : 0),
        std::memory_order_relaxed);

    self->waitCV.notify_one();

    if (self->ring->availableRead() >= self->hasDataThreshold) {
        auto* d = self->hasDataDeferred.exchange(nullptr);
        if (d) d->resolve(d, nullptr, 0);
    }

    return 0;
}

#else
#include "miniaudio.h"

struct AudioRecorderState {
    ma_device   device{};
    ma_context  context{};
    bool        deviceInit{false};
    bool        contextInit{false};

    ma_uint32   sampleRate{0};
    ma_uint32   channels{0};

    std::unique_ptr<RingBuffer> ring;

    std::atomic<bool>      capturing{false};
    std::atomic<ma_uint64> framesIn{0};
    int                    selectedDevice{-1};

    size_t                 hasDataThreshold{0};
    std::atomic<KVMDeferred*> hasDataDeferred{nullptr};

    std::mutex mutex;
    std::mutex waitMutex;
    std::condition_variable waitCV;

    void cleanup(bool fromDestructor = false) {
        capturing.store(false, std::memory_order_release);
        auto* d = hasDataDeferred.exchange(nullptr);
        if (d && !fromDestructor) d->resolve(d, nullptr, 0);
        else if (d) d->reject(d, "Recorder destroyed");
        waitCV.notify_all();
        if (deviceInit) { ma_device_uninit(&device); deviceInit = false; }
        if (contextInit) { ma_context_uninit(&context); contextInit = false; }
        sampleRate = 0;
        channels = 0;
        if (ring) ring->reset();
    }

    ~AudioRecorderState() { cleanup(true); }
};
#endif

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------
static void deleteRecorder(AudioRecorderState* s) { delete s; }
KNativePointer impl_AudioRecorder_GetFinalizer() {
    return fnPtr<AudioRecorderState>(&deleteRecorder);
}
KOALA_INTEROP_DIRECT_0(AudioRecorder_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------
KNativePointer impl_AudioRecorder_Create() {
    return reinterpret_cast<KNativePointer>(new AudioRecorderState());
}
KOALA_INTEROP_DIRECT_0(AudioRecorder_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: open(sampleRate, channels, ringBufferSizeBytes)
// ---------------------------------------------------------------------------
KInt impl_AudioRecorder_Open(KVMContext /*vmContext*/, KNativePointer self, KInt sampleRate, KInt channels, KInt ringBufferSize) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);
    s->cleanup();

    if (sampleRate <= 0 || sampleRate > 192000 || channels <= 0 || channels > 8)
        return -2;
    s->sampleRate = sampleRate;
    s->channels = channels;

    if (ringBufferSize <= 0) {
        ringBufferSize = (KInt)(sampleRate * channels * 2 * 2);
    }
    s->ring = std::make_unique<RingBuffer>((size_t)ringBufferSize);
    s->hasDataThreshold = (size_t)(sampleRate * channels * sizeof(int16_t) / 2);

    return 0;
}
KOALA_INTEROP_CTX_4(AudioRecorder_Open, KInt, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Internal: start the capture device
// ---------------------------------------------------------------------------
#ifdef KOALA_OHOS
static int startCaptureDevice(AudioRecorderState* s) {
    OH_AudioStream_Result res;

    res = OH_AudioStreamBuilder_Create(&s->builder, AUDIOSTREAM_TYPE_CAPTURER);
    if (res != AUDIOSTREAM_SUCCESS) return -1;

    OH_AudioStreamBuilder_SetSamplingRate(s->builder, s->sampleRate);
    OH_AudioStreamBuilder_SetChannelCount(s->builder, s->channels);
    OH_AudioStreamBuilder_SetSampleFormat(s->builder, AUDIOSTREAM_SAMPLE_S16LE);
    OH_AudioStreamBuilder_SetEncodingType(s->builder, AUDIOSTREAM_ENCODING_TYPE_RAW);
    OH_AudioStreamBuilder_SetLatencyMode(s->builder, AUDIOSTREAM_LATENCY_MODE_NORMAL);
    OH_AudioStreamBuilder_SetCapturerInfo(s->builder, AUDIOSTREAM_SOURCE_TYPE_MIC);

    OH_AudioCapturer_Callbacks callbacks;
    memset(&callbacks, 0, sizeof(callbacks));
    callbacks.OH_AudioCapturer_OnReadData = onReadData;
    OH_AudioStreamBuilder_SetCapturerCallback(s->builder, callbacks, s);

    res = OH_AudioStreamBuilder_GenerateCapturer(s->builder, &s->capturer);
    if (res != AUDIOSTREAM_SUCCESS) {
        OH_AudioStreamBuilder_Destroy(s->builder);
        s->builder = nullptr;
        return -2;
    }

    s->framesIn.store(0, std::memory_order_release);

    res = OH_AudioCapturer_Start(s->capturer);
    if (res != AUDIOSTREAM_SUCCESS) {
        OH_AudioCapturer_Release(s->capturer);
        s->capturer = nullptr;
        OH_AudioStreamBuilder_Destroy(s->builder);
        s->builder = nullptr;
        return -3;
    }
    s->capturing.store(true, std::memory_order_release);
    return 0;
}
#else
static int startCaptureDevice(AudioRecorderState* s) {
    if (ma_context_init(nullptr, 0, nullptr, &s->context) != MA_SUCCESS) return -1;
    s->contextInit = true;

    ma_device_config cfg = ma_device_config_init(ma_device_type_capture);
    cfg.capture.format   = ma_format_s16;
    cfg.capture.channels = s->channels;
    cfg.sampleRate       = s->sampleRate;
    cfg.pUserData        = s;
    cfg.dataCallback     = [](ma_device* dev, void*,
                              const void* input, ma_uint32 frameCount) {
        auto* self = static_cast<AudioRecorderState*>(dev->pUserData);
        if (!self || !self->ring) return;

        size_t bytes = (size_t)frameCount * self->channels * sizeof(int16_t);
        auto* src = static_cast<const uint8_t*>(input);
        self->ring->write(src, bytes);

        self->framesIn.fetch_add((ma_uint64)frameCount, std::memory_order_relaxed);

        {
            std::lock_guard<std::mutex> lk(self->waitMutex);
        }
        self->waitCV.notify_one();

        if (self->ring->availableRead() >= self->hasDataThreshold) {
            auto* d = self->hasDataDeferred.exchange(nullptr);
            if (d) d->resolve(d, nullptr, 0);
        }
    };

    if (s->selectedDevice >= 0) {
        ma_device_info* infos = nullptr;
        ma_uint32 count = 0;
        if (ma_context_get_devices(&s->context, nullptr, nullptr, &infos, &count) == MA_SUCCESS) {
            if ((ma_uint32)s->selectedDevice < count) {
                cfg.capture.pDeviceID = &infos[s->selectedDevice].id;
            }
        }
    }

    if (ma_device_init(&s->context, &cfg, &s->device) != MA_SUCCESS) {
        s->cleanup();
        return -2;
    }
    s->deviceInit = true;

    s->framesIn.store(0, std::memory_order_release);

    if (ma_device_start(&s->device) != MA_SUCCESS) {
        s->cleanup();
        return -3;
    }
    s->capturing.store(true, std::memory_order_release);
    return 0;
}
#endif

// ---------------------------------------------------------------------------
// Interop: start()
// ---------------------------------------------------------------------------
KInt impl_AudioRecorder_Start(KNativePointer self) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);

#ifdef KOALA_OHOS
    if (s->capturer && !s->capturing.load(std::memory_order_acquire)) {
        OH_AudioCapturer_Start(s->capturer);
        s->capturing.store(true, std::memory_order_release);
        return 0;
    }
#else
    if (s->deviceInit && !s->capturing.load(std::memory_order_acquire)) {
        ma_device_start(&s->device);
        s->capturing.store(true, std::memory_order_release);
        return 0;
    }
#endif

    if (s->sampleRate == 0 || s->channels == 0) return -2;

    return startCaptureDevice(s);
}
KOALA_INTEROP_DIRECT_1(AudioRecorder_Start, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: pause()
// ---------------------------------------------------------------------------
void impl_AudioRecorder_Pause(KNativePointer self) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
#ifdef KOALA_OHOS
    if (s->capturer) OH_AudioCapturer_Pause(s->capturer);
#else
    if (s->deviceInit) ma_device_stop(&s->device);
#endif
    s->capturing.store(false, std::memory_order_release);
}
KOALA_INTEROP_DIRECT_V1(AudioRecorder_Pause, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: stop()
// ---------------------------------------------------------------------------
void impl_AudioRecorder_Stop(KVMContext /*vmContext*/, KNativePointer self) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    s->cleanup();
}
KOALA_INTEROP_CTX_V1(AudioRecorder_Stop, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: isCapturing()
// ---------------------------------------------------------------------------
KInt impl_AudioRecorder_IsCapturing(KNativePointer self) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    return (s && s->capturing.load(std::memory_order_acquire)) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(AudioRecorder_IsCapturing, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: read(pointer output, i32 maxLength)
// ---------------------------------------------------------------------------
KInt impl_AudioRecorder_Read(KNativePointer self, KNativePointer output, KInt maxLength) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s || !output || maxLength <= 0 || !s->ring) return 0;
    return (KInt)s->ring->read(static_cast<uint8_t*>(output), (size_t)maxLength);
}
KOALA_INTEROP_DIRECT_3(AudioRecorder_Read, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: available()
// ---------------------------------------------------------------------------
KInt impl_AudioRecorder_Available(KNativePointer self) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s || !s->ring) return 0;
    return (KInt)s->ring->availableRead();
}
KOALA_INTEROP_DIRECT_1(AudioRecorder_Available, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getPosition()
// ---------------------------------------------------------------------------
KDouble impl_AudioRecorder_GetPosition(KNativePointer self) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s || s->sampleRate == 0) return 0.0;
    return (KDouble)s->framesIn.load(std::memory_order_acquire) / (KDouble)s->sampleRate;
}
KOALA_INTEROP_DIRECT_1(AudioRecorder_GetPosition, KDouble, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: hasData()
// ---------------------------------------------------------------------------
KVMObjectHandle impl_AudioRecorder_HasData(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    KVMObjectHandle result = nullptr;

    auto* current = s->hasDataDeferred.exchange(nullptr);
    if (current) current->reject(current, "Superseded");

    if (s->ring && s->ring->availableRead() > 0) {
        auto deferred = CreateDeferred(vmContext, &result);
        deferred->resolve(deferred, nullptr, 0);
        return result;
    }

    auto deferred = CreateDeferred(vmContext, &result);
    s->hasDataDeferred.store(deferred);
    return result;
}
KOALA_INTEROP_CTX_1(AudioRecorder_HasData, KVMObjectHandle, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: unblockHasData()
// ---------------------------------------------------------------------------
void impl_AudioRecorder_UnblockHasData(KVMContext /*vmContext*/, KNativePointer self) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s) return;
    auto* d = s->hasDataDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);
}
KOALA_INTEROP_CTX_V1(AudioRecorder_UnblockHasData, KNativePointer)

// ---------------------------------------------------------------------------
// Static: getDeviceCount()
// ---------------------------------------------------------------------------
#ifdef KOALA_OHOS
KInt impl_AudioRecorder_GetDeviceCount() {
    OH_AudioRoutingManager* mgr = nullptr;
    if (OH_AudioManager_GetAudioRoutingManager(&mgr) != AUDIOCOMMON_RESULT_SUCCESS) return 0;
    OH_AudioDeviceDescriptorArray* devices = nullptr;
    if (OH_AudioRoutingManager_GetDevices(mgr, AUDIO_DEVICE_FLAG_INPUT, &devices) != AUDIOCOMMON_RESULT_SUCCESS)
        return 0;
    uint32_t count = devices ? devices->size : 0;
    OH_AudioRoutingManager_ReleaseDevices(mgr, devices);
    return (KInt)count;
}
#else
KInt impl_AudioRecorder_GetDeviceCount() {
    ma_context ctx;
    if (ma_context_init(nullptr, 0, nullptr, &ctx) != MA_SUCCESS) return 0;
    ma_uint32 count = 0;
    ma_context_get_devices(&ctx, nullptr, nullptr, nullptr, &count);
    ma_context_uninit(&ctx);
    return (KInt)count;
}
#endif
KOALA_INTEROP_DIRECT_0(AudioRecorder_GetDeviceCount, KInt)

// ---------------------------------------------------------------------------
// Static: getDeviceName(i32)
// ---------------------------------------------------------------------------
#ifdef KOALA_OHOS
KStringPtr impl_AudioRecorder_GetDeviceName(KInt index) {
    OH_AudioRoutingManager* mgr = nullptr;
    if (OH_AudioManager_GetAudioRoutingManager(&mgr) != AUDIOCOMMON_RESULT_SUCCESS)
        return KStringPtr("");
    OH_AudioDeviceDescriptorArray* devices = nullptr;
    if (OH_AudioRoutingManager_GetDevices(mgr, AUDIO_DEVICE_FLAG_INPUT, &devices) != AUDIOCOMMON_RESULT_SUCCESS)
        return KStringPtr("");
    if (index >= 0 && devices && (uint32_t)index < devices->size && devices->descriptors[index]) {
        char* name = nullptr;
        OH_AudioDeviceDescriptor_GetDeviceName(devices->descriptors[index], &name);
        KStringPtr result(name ? name : "", name ? strlen(name) : 0, true);
        OH_AudioRoutingManager_ReleaseDevices(mgr, devices);
        return result;
    }
    OH_AudioRoutingManager_ReleaseDevices(mgr, devices);
    return KStringPtr("");
}
#else
KStringPtr impl_AudioRecorder_GetDeviceName(KInt index) {
    ma_context ctx;
    if (ma_context_init(nullptr, 0, nullptr, &ctx) != MA_SUCCESS)
        return KStringPtr("");
    ma_device_info* infos = nullptr;
    ma_uint32 count = 0;
    ma_context_get_devices(&ctx, nullptr, nullptr, &infos, &count);
    if (index >= 0 && (ma_uint32)index < count && infos) {
        const char* name = infos[index].name;
        KStringPtr result(name, strlen(name), true);
        ma_context_uninit(&ctx);
        return result;
    }
    ma_context_uninit(&ctx);
    return KStringPtr("");
}
#endif
KOALA_INTEROP_1(AudioRecorder_GetDeviceName, KStringPtr, KInt)

// ---------------------------------------------------------------------------
// Interop: selectDevice(i32)
// ---------------------------------------------------------------------------
void impl_AudioRecorder_SelectDevice(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
#ifndef KOALA_OHOS
    s->selectedDevice = index;
#endif
}
KOALA_INTEROP_DIRECT_V2(AudioRecorder_SelectDevice, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: readBlocking(pointer output, i32 maxLength, i32 timeoutMs)
// ---------------------------------------------------------------------------
KInt impl_AudioRecorder_ReadBlocking(KNativePointer self, KNativePointer output, KInt maxLength, KInt timeoutMs) {
    auto* s = reinterpret_cast<AudioRecorderState*>(self);
    if (!s || !output || maxLength <= 0 || !s->ring) return 0;

    std::unique_lock<std::mutex> lock(s->waitMutex);
    bool ok = s->waitCV.wait_for(lock,
        std::chrono::milliseconds(timeoutMs),
        [s] { return s->ring->availableRead() > 0 || !s->capturing.load(std::memory_order_acquire); });

    if (!ok || !s->capturing.load(std::memory_order_acquire)) return 0;

    return (KInt)s->ring->read(static_cast<uint8_t*>(output), (size_t)maxLength);
}
KOALA_INTEROP_DIRECT_4(AudioRecorder_ReadBlocking, KInt, KNativePointer, KNativePointer, KInt, KInt)
