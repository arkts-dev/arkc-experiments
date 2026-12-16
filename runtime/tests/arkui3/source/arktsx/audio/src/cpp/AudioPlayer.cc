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

#ifdef KOALA_OHOS
// ---------------------------------------------------------------------------
// OHOS OHAudio backend
// ---------------------------------------------------------------------------
#include <ohaudio/native_audiostreambuilder.h>
#include <ohaudio/native_audiorenderer.h>
#include <ohaudio/native_audio_manager.h>
#include <ohaudio/native_audio_routing_manager.h>

struct AudioPlayerState {
    OH_AudioStreamBuilder* builder{nullptr};
    OH_AudioRenderer*      renderer{nullptr};

    int32_t sampleRate{0};
    int32_t channels{0};

    std::unique_ptr<RingBuffer> ring;

    std::atomic<bool>   playing{false};
    std::atomic<float>  volume{1.0f};
    std::atomic<int64_t> framesOut{0};

    std::atomic<KVMDeferred*> needDataDeferred{nullptr};

    std::mutex mutex;

    void cleanup(bool fromDestructor = false) {
        playing.store(false, std::memory_order_release);
        auto* d = needDataDeferred.exchange(nullptr);
        if (d && !fromDestructor) d->resolve(d, nullptr, 0);
        else if (d) d->reject(d, "Player destroyed");
        if (renderer) {
            OH_AudioRenderer_Stop(renderer);
            OH_AudioRenderer_Release(renderer);
            renderer = nullptr;
        }
        if (builder) {
            OH_AudioStreamBuilder_Destroy(builder);
            builder = nullptr;
        }
        sampleRate = 0;
        channels = 0;
        if (ring) ring->reset();
    }

    ~AudioPlayerState() { cleanup(true); }
};

// OHAudio write data callback — reads from ring buffer into audio output.
static int32_t onWriteData(OH_AudioRenderer* renderer, void* userData,
                           void* audioData, int32_t audioDataSize) {
    auto* self = static_cast<AudioPlayerState*>(userData);
    if (!self || !self->ring) {
        memset(audioData, 0, audioDataSize);
        return 0;
    }

    size_t got = self->ring->read(static_cast<uint8_t*>(audioData), (size_t)audioDataSize);

    float vol = self->volume.load(std::memory_order_relaxed);
    if (got > 0 && (vol < 0.99f || vol > 1.01f)) {
        auto* samples = static_cast<int16_t*>(audioData);
        size_t sampleCount = got / sizeof(int16_t);
        for (size_t i = 0; i < sampleCount; i++) {
            float v = (float)samples[i] * vol;
            if (v > 32767.0f) v = 32767.0f;
            if (v < -32768.0f) v = -32768.0f;
            samples[i] = (int16_t)v;
        }
    }

    if (got < (size_t)audioDataSize) {
        memset(static_cast<uint8_t*>(audioData) + got, 0, audioDataSize - got);
    }

    int32_t ch = self->channels;
    if (ch > 0) {
        size_t framesPlayed = (size_t)audioDataSize / (ch * sizeof(int16_t));
        self->framesOut.fetch_add((int64_t)framesPlayed, std::memory_order_relaxed);
    }

    // Threshold: 0.5 seconds of 16-bit PCM remaining
    if (self->ring->availableRead() < (size_t)(self->sampleRate * self->channels * sizeof(int16_t) / 2)) {
        auto* d = self->needDataDeferred.exchange(nullptr);
        if (d) d->resolve(d, nullptr, 0);
    }

    return 0;
}

#else
// ---------------------------------------------------------------------------
// miniaudio backend (Linux, macOS, iOS, Windows, Android)
// ---------------------------------------------------------------------------
#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"

struct AudioPlayerState {
    ma_device   device{};
    ma_context  context{};
    bool        deviceInit{false};
    bool        contextInit{false};

    ma_uint32   sampleRate{0};
    ma_uint32   channels{0};

    std::unique_ptr<RingBuffer> ring;

    std::atomic<bool>      playing{false};
    std::atomic<float>     volume{1.0f};
    std::atomic<ma_uint64> framesOut{0};
    int                    selectedDevice{-1};

    std::atomic<KVMDeferred*> needDataDeferred{nullptr};

    std::mutex mutex;

    void cleanup(bool fromDestructor = false) {
        playing.store(false, std::memory_order_release);
        auto* d = needDataDeferred.exchange(nullptr);
        if (d && !fromDestructor) d->resolve(d, nullptr, 0);
        else if (d) d->reject(d, "Player destroyed");
        if (deviceInit) { ma_device_uninit(&device); deviceInit = false; }
        if (contextInit) { ma_context_uninit(&context); contextInit = false; }
        sampleRate = 0;
        channels = 0;
        if (ring) ring->reset();
    }

    ~AudioPlayerState() { cleanup(true); }
};
#endif

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------
static void deletePlayer(AudioPlayerState* s) { delete s; }
KNativePointer impl_AudioPlayer_GetFinalizer() {
    return fnPtr<AudioPlayerState>(&deletePlayer);
}
KOALA_INTEROP_DIRECT_0(AudioPlayer_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------
KNativePointer impl_AudioPlayer_Create() {
    return reinterpret_cast<KNativePointer>(new AudioPlayerState());
}
KOALA_INTEROP_DIRECT_0(AudioPlayer_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: open(sampleRate, channels, ringBufferSizeBytes)
// ---------------------------------------------------------------------------
KInt impl_AudioPlayer_Open(KVMContext /*vmContext*/, KNativePointer self, KInt sampleRate, KInt channels, KInt ringBufferSize) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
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

    return 0;
}
KOALA_INTEROP_CTX_4(AudioPlayer_Open, KInt, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Internal: start the audio device
// ---------------------------------------------------------------------------
#ifdef KOALA_OHOS
static int startDevice(AudioPlayerState* s) {
    OH_AudioStream_Result res;

    res = OH_AudioStreamBuilder_Create(&s->builder, AUDIOSTREAM_TYPE_RENDERER);
    if (res != AUDIOSTREAM_SUCCESS) return -1;

    OH_AudioStreamBuilder_SetSamplingRate(s->builder, s->sampleRate);
    OH_AudioStreamBuilder_SetChannelCount(s->builder, s->channels);
    OH_AudioStreamBuilder_SetSampleFormat(s->builder, AUDIOSTREAM_SAMPLE_S16LE);
    OH_AudioStreamBuilder_SetEncodingType(s->builder, AUDIOSTREAM_ENCODING_TYPE_RAW);
    OH_AudioStreamBuilder_SetLatencyMode(s->builder, AUDIOSTREAM_LATENCY_MODE_NORMAL);
    OH_AudioStreamBuilder_SetRendererInfo(s->builder, AUDIOSTREAM_USAGE_MUSIC);

    OH_AudioRenderer_Callbacks callbacks;
    memset(&callbacks, 0, sizeof(callbacks));
    callbacks.OH_AudioRenderer_OnWriteData = onWriteData;
    OH_AudioStreamBuilder_SetRendererCallback(s->builder, callbacks, s);

    res = OH_AudioStreamBuilder_GenerateRenderer(s->builder, &s->renderer);
    if (res != AUDIOSTREAM_SUCCESS) {
        OH_AudioStreamBuilder_Destroy(s->builder);
        s->builder = nullptr;
        return -2;
    }

    s->framesOut.store(0, std::memory_order_release);

    res = OH_AudioRenderer_Start(s->renderer);
    if (res != AUDIOSTREAM_SUCCESS) {
        OH_AudioRenderer_Release(s->renderer);
        s->renderer = nullptr;
        OH_AudioStreamBuilder_Destroy(s->builder);
        s->builder = nullptr;
        return -3;
    }
    s->playing.store(true, std::memory_order_release);
    return 0;
}
#else
static int startDevice(AudioPlayerState* s) {
    if (ma_context_init(nullptr, 0, nullptr, &s->context) != MA_SUCCESS) return -1;
    s->contextInit = true;

    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format   = ma_format_s16;
    cfg.playback.channels = s->channels;
    cfg.sampleRate        = s->sampleRate;
    cfg.pUserData         = s;
    cfg.dataCallback      = [](ma_device* dev, void* out,
                               const void*, ma_uint32 frameCount) {
        auto* self = static_cast<AudioPlayerState*>(dev->pUserData);
        if (!self || !self->ring) {
            memset(out, 0, (size_t)frameCount * 2);
            return;
        }

        size_t bytesNeeded = (size_t)frameCount * self->channels * sizeof(int16_t);
        size_t got = self->ring->read(static_cast<uint8_t*>(out), bytesNeeded);

        float vol = self->volume.load(std::memory_order_relaxed);
        if (got > 0 && (vol < 0.99f || vol > 1.01f)) {
            auto* samples = static_cast<int16_t*>(out);
            size_t sampleCount = got / sizeof(int16_t);
            for (size_t i = 0; i < sampleCount; i++) {
                float v = (float)samples[i] * vol;
                if (v > 32767.0f) v = 32767.0f;
                if (v < -32768.0f) v = -32768.0f;
                samples[i] = (int16_t)v;
            }
        }

        if (got < bytesNeeded) {
            memset(static_cast<uint8_t*>(out) + got, 0, bytesNeeded - got);
        }

        // Advance the position by the full frameCount the device consumed —
        // silence included. Counting only `got` freezes getPosition() whenever
        // the ring underruns, and the video engine's audio-master clock reads
        // getPosition(), so a freeze stalls every frame at its current pts
        // (visibly: the first frame, which is black for the BBB fixture).
        size_t framesPlayed = frameCount;
        self->framesOut.fetch_add((ma_uint64)framesPlayed, std::memory_order_relaxed);

        // Threshold: 0.5 seconds of 16-bit PCM remaining
        if (self->ring->availableRead() < (size_t)(self->sampleRate * self->channels * sizeof(int16_t) / 2)) {
            auto* d = self->needDataDeferred.exchange(nullptr);
            if (d) d->resolve(d, nullptr, 0);
        }
    };

    if (s->selectedDevice >= 0) {
        ma_device_info* infos = nullptr;
        ma_uint32 count = 0;
        if (ma_context_get_devices(&s->context, &infos, &count, nullptr, nullptr) == MA_SUCCESS) {
            if ((ma_uint32)s->selectedDevice < count) {
                cfg.playback.pDeviceID = &infos[s->selectedDevice].id;
            }
        }
    }

    if (ma_device_init(&s->context, &cfg, &s->device) != MA_SUCCESS) {
        s->cleanup();
        return -2;
    }
    s->deviceInit = true;

    s->framesOut.store(0, std::memory_order_release);

    if (ma_device_start(&s->device) != MA_SUCCESS) {
        s->cleanup();
        return -3;
    }
    s->playing.store(true, std::memory_order_release);
    return 0;
}
#endif

// ---------------------------------------------------------------------------
// Interop: write(pointer data, i32 length)
// ---------------------------------------------------------------------------
KInt impl_AudioPlayer_Write(KNativePointer self, KNativePointer data, KInt length) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s || !data || length <= 0 || !s->ring) return 0;
    auto* bytes = static_cast<const uint8_t*>(data);
    return (KInt)s->ring->write(bytes, (size_t)length);
}
KOALA_INTEROP_DIRECT_3(AudioPlayer_Write, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: play()
// ---------------------------------------------------------------------------
KInt impl_AudioPlayer_Play(KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);

#ifdef KOALA_OHOS
    if (s->renderer && !s->playing.load(std::memory_order_acquire)) {
        OH_AudioRenderer_Start(s->renderer);
        s->playing.store(true, std::memory_order_release);
        return 0;
    }
#else
    if (s->deviceInit && !s->playing.load(std::memory_order_acquire)) {
        ma_device_start(&s->device);
        s->playing.store(true, std::memory_order_release);
        return 0;
    }
#endif

    if (s->sampleRate == 0 || s->channels == 0) return -2;

    return startDevice(s);
}
KOALA_INTEROP_DIRECT_1(AudioPlayer_Play, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: pause()
// ---------------------------------------------------------------------------
void impl_AudioPlayer_Pause(KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
#ifdef KOALA_OHOS
    if (s->renderer) OH_AudioRenderer_Pause(s->renderer);
#else
    if (s->deviceInit) ma_device_stop(&s->device);
#endif
    s->playing.store(false, std::memory_order_release);
}
KOALA_INTEROP_DIRECT_V1(AudioPlayer_Pause, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: stop()
// ---------------------------------------------------------------------------
void impl_AudioPlayer_Stop(KVMContext /*vmContext*/, KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    s->cleanup();
}
KOALA_INTEROP_CTX_V1(AudioPlayer_Stop, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: setVolume(f32)
// ---------------------------------------------------------------------------
void impl_AudioPlayer_SetVolume(KNativePointer self, KFloat volume) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s) return;
    if (volume < 0.0f) volume = 0.0f;
    if (volume > 1.0f) volume = 1.0f;
    s->volume.store(volume, std::memory_order_release);
}
KOALA_INTEROP_DIRECT_V2(AudioPlayer_SetVolume, KNativePointer, KFloat)

// ---------------------------------------------------------------------------
// Interop: isPlaying()
// ---------------------------------------------------------------------------
KInt impl_AudioPlayer_IsPlaying(KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    return (s && s->playing.load(std::memory_order_acquire)) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(AudioPlayer_IsPlaying, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: available()
// ---------------------------------------------------------------------------
KInt impl_AudioPlayer_Available(KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s || !s->ring) return 0;
    return (KInt)s->ring->availableWrite();
}
KOALA_INTEROP_DIRECT_1(AudioPlayer_Available, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: buffered()
// ---------------------------------------------------------------------------
KInt impl_AudioPlayer_Buffered(KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s || !s->ring) return 0;
    return (KInt)s->ring->availableRead();
}
KOALA_INTEROP_DIRECT_1(AudioPlayer_Buffered, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getPosition()
// ---------------------------------------------------------------------------
KDouble impl_AudioPlayer_GetPosition(KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s || s->sampleRate == 0) return 0.0;
    return (KDouble)s->framesOut.load(std::memory_order_acquire) / (KDouble)s->sampleRate;
}
KOALA_INTEROP_DIRECT_1(AudioPlayer_GetPosition, KDouble, KNativePointer)

// ---------------------------------------------------------------------------
// Static: getDeviceCount()
// ---------------------------------------------------------------------------
#ifdef KOALA_OHOS
KInt impl_AudioPlayer_GetDeviceCount() {
    OH_AudioRoutingManager* mgr = nullptr;
    if (OH_AudioManager_GetAudioRoutingManager(&mgr) != AUDIOCOMMON_RESULT_SUCCESS) return 0;
    OH_AudioDeviceDescriptorArray* devices = nullptr;
    if (OH_AudioRoutingManager_GetDevices(mgr, AUDIO_DEVICE_FLAG_OUTPUT, &devices) != AUDIOCOMMON_RESULT_SUCCESS)
        return 0;
    uint32_t count = devices ? devices->size : 0;
    OH_AudioRoutingManager_ReleaseDevices(mgr, devices);
    return (KInt)count;
}
#else
KInt impl_AudioPlayer_GetDeviceCount() {
    ma_context ctx;
    if (ma_context_init(nullptr, 0, nullptr, &ctx) != MA_SUCCESS) return 0;
    ma_uint32 count = 0;
    ma_context_get_devices(&ctx, nullptr, &count, nullptr, nullptr);
    ma_context_uninit(&ctx);
    return (KInt)count;
}
#endif
KOALA_INTEROP_DIRECT_0(AudioPlayer_GetDeviceCount, KInt)

// ---------------------------------------------------------------------------
// Static: getDeviceName(i32)
// ---------------------------------------------------------------------------
#ifdef KOALA_OHOS
KStringPtr impl_AudioPlayer_GetDeviceName(KInt index) {
    OH_AudioRoutingManager* mgr = nullptr;
    if (OH_AudioManager_GetAudioRoutingManager(&mgr) != AUDIOCOMMON_RESULT_SUCCESS)
        return KStringPtr("");
    OH_AudioDeviceDescriptorArray* devices = nullptr;
    if (OH_AudioRoutingManager_GetDevices(mgr, AUDIO_DEVICE_FLAG_OUTPUT, &devices) != AUDIOCOMMON_RESULT_SUCCESS)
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
KStringPtr impl_AudioPlayer_GetDeviceName(KInt index) {
    ma_context ctx;
    if (ma_context_init(nullptr, 0, nullptr, &ctx) != MA_SUCCESS)
        return KStringPtr("");
    ma_device_info* infos = nullptr;
    ma_uint32 count = 0;
    ma_context_get_devices(&ctx, &infos, &count, nullptr, nullptr);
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
KOALA_INTEROP_1(AudioPlayer_GetDeviceName, KStringPtr, KInt)

// ---------------------------------------------------------------------------
// Interop: selectDevice(i32)
// ---------------------------------------------------------------------------
void impl_AudioPlayer_SelectDevice(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
#ifndef KOALA_OHOS
    s->selectedDevice = index;
#endif
}
KOALA_INTEROP_DIRECT_V2(AudioPlayer_SelectDevice, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: needData()
// ---------------------------------------------------------------------------
KVMObjectHandle impl_AudioPlayer_NeedData(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s) return nullptr;
    KVMObjectHandle result = nullptr;

    auto* current = s->needDataDeferred.exchange(nullptr);
    // Resolve (not reject) a superseded waiter: rejecting from here crosses
    // into the VM with a null reason, which the ANI interop layer reports as
    // a fatal error. Resolving matches unblockNeedData()'s semantics — the
    // awaiter wakes, re-checks available(), and awaits the fresh deferred if
    // the ring is still full.
    if (current) current->resolve(current, nullptr, 0);

    auto next = CreateDeferred(vmContext, &result);
    KVMDeferred* null = nullptr;
    while (!s->needDataDeferred.compare_exchange_strong(null, next)) {}

    return result;
}
KOALA_INTEROP_CTX_1(AudioPlayer_NeedData, KVMObjectHandle, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: unblockNeedData()
// ---------------------------------------------------------------------------
void impl_AudioPlayer_UnblockNeedData(KVMContext /*vmContext*/, KNativePointer self) {
    auto* s = reinterpret_cast<AudioPlayerState*>(self);
    if (!s) return;
    auto* d = s->needDataDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);
}
KOALA_INTEROP_CTX_V1(AudioPlayer_UnblockNeedData, KNativePointer)
