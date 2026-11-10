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

#include "graphics-interop.h"
#include "graphics-interop-utils.h"

#include "include/gpu/ganesh/GrDirectContext.h"
#include "include/gpu/ganesh/GrBackendSurface.h"
#include "SkImage.h"
#include "SkPixmap.h"
#include "SkColorSpace.h"
#include "ganesh/SkImageGanesh.h"

#include <atomic>
#include <cstring>
#include <mutex>

struct VideoTextureState {
    GrDirectContext* context;
    GrBackendTexture backendTexture;
    sk_sp<SkImage> image;
    RedrawerPeerBase* peer;   // for makeCurrent access
    void* frame;              // frame pointer for makeCurrent
    int width;
    int height;
    bool valid;

    // CPU staging buffer for deferred upload.
    // Frame data is stored here when it arrives (from timer callback),
    // then uploaded to GPU during the next getImage() call when we
    // temporarily acquire the GL context.
    std::vector<uint8_t> stagingBuffer;
    std::atomic<bool> hasPendingFrame;
    std::mutex stagingMutex;

    VideoTextureState()
        : context(nullptr),
          peer(nullptr),
          frame(nullptr),
          width(0),
          height(0),
          valid(false),
          hasPendingFrame(false) {}

    // Temporarily make the GL context current, do work, then release it.
    // Returns true if context was successfully acquired.
    bool withGLContext(std::function<void()> fn) {
        if (!peer || !peer->makeCurrent) return false;
        if (!peer->makeCurrent(peer->engine, frame)) return false;
        fn();
        peer->makeCurrent(peer->engine, nullptr);
        return true;
    }

    // Upload staged frame data to the GPU texture.
    // Must be called with GL context current (i.e., inside withGLContext).
    bool uploadStagedFrame() {
        if (!valid || !context) return false;

        SkImageInfo info = SkImageInfo::Make(width, height,
                                             kRGBA_8888_SkColorType,
                                             kOpaque_SkAlphaType,
                                             SkColorSpace::MakeSRGB());

        SkPixmap pixmap(info, stagingBuffer.data(), info.minRowBytes());
        bool success = context->updateBackendTexture(
            backendTexture,
            pixmap,
            kTopLeft_GrSurfaceOrigin);
        return success;
    }
};

static void releaseVideoTexture(SkRefCnt* p) {
    auto* state = reinterpret_cast<VideoTextureState*>(p);
    if (state) {
        if (state->valid && state->context) {
            // Delete backend texture with GL context current
            if (state->peer && state->peer->makeCurrent) {
                state->peer->makeCurrent(state->peer->engine, state->frame);
                state->context->deleteBackendTexture(state->backendTexture);
                state->peer->makeCurrent(state->peer->engine, nullptr);
            } else {
                // Fallback: try without context (may leak GPU resources)
                state->context->deleteBackendTexture(state->backendTexture);
            }
        }
        delete state;
    }
}

KNativePointer impl_VideoTexture_GetFinalizer() {
    return fnPtr<SkRefCnt>(&releaseVideoTexture);
}
KOALA_INTEROP_DIRECT_0(VideoTexture_GetFinalizer, KNativePointer)

KNativePointer impl_VideoTexture_Create(
    KNativePointer contextPtr,
    KInt width,
    KInt height,
    KNativePointer peerPtr,
    KNativePointer framePtr)
{
    auto* context = graphics_ptr<GrDirectContext>(contextPtr);
    if (!context) return nullptr;

    auto* peer = graphics_ptr<RedrawerPeerBase>(peerPtr);

    auto* state = new VideoTextureState();
    state->context = context;
    state->peer = peer;
    state->frame = framePtr;
    state->width = width;
    state->height = height;
    state->valid = false;

    // Pre-allocate the CPU staging buffer
    size_t rowBytes = width * 4; // RGBA_8888
    size_t frameSize = rowBytes * height;
    state->stagingBuffer.resize(frameSize, 0);

    // Create the backend texture with GL context current.
    // This is necessary because createBackendTexture issues GL commands.
    bool created = state->withGLContext([&]() {
        SkImageInfo info = SkImageInfo::Make(width, height,
                                             kRGBA_8888_SkColorType,
                                             kOpaque_SkAlphaType,
                                             SkColorSpace::MakeSRGB());

        SkPixmap pixmap(info, state->stagingBuffer.data(), info.minRowBytes());

        state->backendTexture = context->createBackendTexture(
            pixmap,
            kTopLeft_GrSurfaceOrigin,
            GrRenderable::kNo,
            GrProtected::kNo);

        if (!state->backendTexture.isValid()) return;

        state->image = SkImages::BorrowTextureFrom(
            context,
            state->backendTexture,
            kTopLeft_GrSurfaceOrigin,
            kRGBA_8888_SkColorType,
            kOpaque_SkAlphaType,
            SkColorSpace::MakeSRGB());

        if (state->image) {
            state->valid = true;
        }
    });

    if (!created || !state->valid) {
        if (state->backendTexture.isValid()) {
            state->withGLContext([&]() {
                context->deleteBackendTexture(state->backendTexture);
            });
        }
        delete state;
        return nullptr;
    }

    return graphics_register_ptr(reinterpret_cast<SkRefCnt*>(state));
}
KOALA_INTEROP_DIRECT_5(VideoTexture_Create, KNativePointer, KNativePointer, KInt, KInt, KNativePointer, KNativePointer)

KBoolean impl_VideoTexture_UpdateFrame(KNativePointer handle, KInteropBuffer pixels) {
    auto* state = reinterpret_cast<VideoTextureState*>(handle);
    if (!state || !state->valid || !state->context) return false;

    // Stage the pixel data in CPU memory (no GL calls needed).
    // The data will be uploaded to GPU during the next getImage() call.
    {
        std::lock_guard<std::mutex> lock(state->stagingMutex);
        size_t rowBytes = state->width * 4;
        size_t frameSize = rowBytes * state->height;
        size_t copySize = std::min(static_cast<size_t>(pixels.length), frameSize);
        std::memcpy(state->stagingBuffer.data(), pixels.data, copySize);
        state->hasPendingFrame.store(true, std::memory_order_release);
    }

    return true;
}
KOALA_INTEROP_2(VideoTexture_UpdateFrame, KBoolean, KNativePointer, KInteropBuffer)

KBoolean impl_VideoTexture_UpdateFrameFromPointer(KNativePointer handle, KNativePointer pixelsPtr, KInt length) {
    auto* state = reinterpret_cast<VideoTextureState*>(handle);
    if (!state || !state->valid || !state->context) return false;

    // Stage the pixel data in CPU memory (no GL calls needed).
    // The data will be uploaded to GPU during the next getImage() call.
    {
        std::lock_guard<std::mutex> lock(state->stagingMutex);
        size_t rowBytes = state->width * 4;
        size_t frameSize = rowBytes * state->height;
        size_t copySize = static_cast<size_t>(length) < frameSize
            ? static_cast<size_t>(length) : frameSize;
        std::memcpy(state->stagingBuffer.data(),
                    reinterpret_cast<const void*>(pixelsPtr),
                    copySize);
        state->hasPendingFrame.store(true, std::memory_order_release);
    }

    return true;
}
KOALA_INTEROP_DIRECT_3(VideoTexture_UpdateFrameFromPointer, KBoolean, KNativePointer, KNativePointer, KInt)

KNativePointer impl_VideoTexture_GetImage(KNativePointer handle) {
    auto* state = reinterpret_cast<VideoTextureState*>(handle);
    if (!state || !state->valid) return nullptr;

    // If there's a pending frame, upload it to the GPU now.
    // We temporarily acquire the GL context for the upload.
    if (state->hasPendingFrame.load(std::memory_order_acquire)) {
        std::lock_guard<std::mutex> lock(state->stagingMutex);
        if (state->hasPendingFrame.load(std::memory_order_relaxed)) {
            state->withGLContext([&]() {
                state->uploadStagedFrame();
                // Create a new SkImage from the updated texture
                // to ensure Skia picks up the new contents.
                auto image = SkImages::BorrowTextureFrom(
                    state->context,
                    state->backendTexture,
                    kTopLeft_GrSurfaceOrigin,
                    kRGBA_8888_SkColorType,
                    kOpaque_SkAlphaType,
                    SkColorSpace::MakeSRGB());
                if (image) {
                    state->image = image;
                }
            });
            state->hasPendingFrame.store(false, std::memory_order_release);
        }
    }

    if (!state->image) return nullptr;

    // Return a new reference to the image.
    // The caller takes ownership of this reference.
    state->image->ref();
    return graphics_register_existing_refptr(state->image.get());
}
KOALA_INTEROP_DIRECT_1(VideoTexture_GetImage, KNativePointer, KNativePointer)
