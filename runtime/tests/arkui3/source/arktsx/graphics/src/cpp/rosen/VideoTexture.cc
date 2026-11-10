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

#include "rosen-interop.h"

#include <atomic>
#include <cstring>
#include <mutex>
#include <vector>

struct VideoTextureState {
    OH_Drawing_Bitmap* bitmap;
    RedrawerPeerBase* peer;   // for makeCurrent access (future use)
    void* frame;              // frame pointer (future use)
    int width;
    int height;
    bool valid;

    // CPU staging buffer for deferred upload.
    // Frame data is stored here when it arrives (from timer callback),
    // then converted to bitmap/image during the next getImage() call.
    std::vector<uint8_t> stagingBuffer;
    std::atomic<bool> hasPendingFrame;
    std::mutex stagingMutex;

    VideoTextureState()
        : bitmap(nullptr),
          peer(nullptr),
          frame(nullptr),
          width(0),
          height(0),
          valid(false),
          hasPendingFrame(false) {}
};

static void releaseVideoTexture(VideoTextureState* p) {
    if (p) {
        if (p->bitmap) {
            OH_Drawing_BitmapDestroy(p->bitmap);
            p->bitmap = nullptr;
        }
        delete p;
    }
}

KNativePointer impl_VideoTexture_GetFinalizer() {
    return fnPtr<VideoTextureState>(&releaseVideoTexture);
}
KOALA_INTEROP_DIRECT_0(VideoTexture_GetFinalizer, KNativePointer)

KNativePointer impl_VideoTexture_Create(
    KNativePointer contextPtr,
    KInt width,
    KInt height,
    KNativePointer peerPtr,
    KNativePointer framePtr)
{
    (void)contextPtr;  // OH_Drawing doesn't require separate context

    // Validate dimensions
    if (width <= 0 || height <= 0) {
        return nullptr;
    }

    auto* peer = graphics_ptr<RedrawerPeerBase>(peerPtr);
    // peer can be null for some use cases

    auto* state = new VideoTextureState();
    state->peer = peer;
    state->frame = framePtr;
    state->width = width;
    state->height = height;
    state->valid = false;

    // Pre-allocate the CPU staging buffer
    size_t rowBytes = width * 4; // RGBA_8888
    size_t frameSize = rowBytes * height;
    state->stagingBuffer.resize(frameSize, 0);

    // Create the bitmap with RGBA_8888 format
    OH_Drawing_Image_Info imageInfo;
    imageInfo.width = width;
    imageInfo.height = height;
    imageInfo.colorType = COLOR_FORMAT_RGBA_8888;
    imageInfo.alphaType = ALPHA_FORMAT_OPAQUE;

    state->bitmap = OH_Drawing_BitmapCreate();
    if (!state->bitmap) {
        delete state;
        return nullptr;
    }

    OH_Drawing_BitmapFormat bitmapFormat { COLOR_FORMAT_RGBA_8888, ALPHA_FORMAT_OPAQUE };
    OH_Drawing_BitmapBuild(state->bitmap, imageInfo.width, imageInfo.height, &bitmapFormat);

    // Mark as valid (no initial image needed - created on demand in GetImage)
    state->valid = true;

    return graphics_register_ptr(state);
}
KOALA_INTEROP_DIRECT_5(VideoTexture_Create, KNativePointer, KNativePointer, KInt, KInt, KNativePointer, KNativePointer)

KBoolean impl_VideoTexture_UpdateFrame(KNativePointer handle, KInteropBuffer pixels) {
    auto* state = reinterpret_cast<VideoTextureState*>(handle);
    if (!state || !state->valid) return false;

    // Stage the pixel data in CPU memory.
    // The data will be uploaded to bitmap during the next getImage() call.
    {
        std::lock_guard<std::mutex> lock(state->stagingMutex);
        size_t rowBytes = state->width * 4;
        size_t frameSize = rowBytes * state->height;
        size_t copySize = pixels.length < frameSize ? pixels.length : frameSize;
        std::memcpy(state->stagingBuffer.data(), pixels.data, copySize);
        state->hasPendingFrame.store(true, std::memory_order_release);
    }

    return true;
}
KOALA_INTEROP_2(VideoTexture_UpdateFrame, KBoolean, KNativePointer, KInteropBuffer)

KBoolean impl_VideoTexture_UpdateFrameFromPointer(KNativePointer handle, KNativePointer pixelsPtr, KInt length) {
    auto* state = reinterpret_cast<VideoTextureState*>(handle);
    if (!state || !state->valid) return false;

    // Stage the pixel data in CPU memory.
    // The data will be uploaded to bitmap during the next getImage() call.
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

    // If there's a pending frame, upload it to the bitmap now.
    if (state->hasPendingFrame.load(std::memory_order_acquire)) {
        std::lock_guard<std::mutex> lock(state->stagingMutex);
        if (state->hasPendingFrame.load(std::memory_order_relaxed)) {
            // Copy staging buffer to bitmap
            void* bitmapPixels = OH_Drawing_BitmapGetPixels(state->bitmap);
            if (bitmapPixels) {
                size_t frameSize = state->width * 4 * state->height;
                std::memcpy(bitmapPixels, state->stagingBuffer.data(), frameSize);
            }
            state->hasPendingFrame.store(false, std::memory_order_release);
        }
    }

    // Create a new image from the current bitmap state.
    // Each call creates a new image with independent lifecycle.
    ImagePtr* image = new ImagePtr(OH_Drawing_ImageCreate(), ImageDeleter());

    if (!OH_Drawing_ImageBuildFromBitmap(image->get(), state->bitmap)) {
        delete image;
        return nullptr;
    }

    return graphics_register_ptr(image);
}
KOALA_INTEROP_DIRECT_1(VideoTexture_GetImage, KNativePointer, KNativePointer)
