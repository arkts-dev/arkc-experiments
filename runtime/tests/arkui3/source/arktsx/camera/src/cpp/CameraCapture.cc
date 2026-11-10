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

#include "camera-interop.h"

#include <mutex>
#include <condition_variable>
#include <atomic>
#include <vector>
#include <cstring>
#include <algorithm>
#include <chrono>
#include <unordered_map>
#include <utility>

#include "ring-buffer.h"

#ifdef KOALA_ANDROID

#include <camera/NdkCameraDevice.h>
#include <camera/NdkCameraManager.h>
#include <camera/NdkCameraMetadataTags.h>
#include <media/NdkImageReader.h>
#include <media/NdkImage.h>

#include <cctype>
#include <android/log.h>

#define CAM_LOG(fmt, ...) __android_log_print(ANDROID_LOG_INFO, "CameraNative", fmt, ##__VA_ARGS__)

// Validate that a camera ID is safe: non-empty, no path traversal, reasonable length
static bool isValidCameraId(const std::string& id) {
    if (id.empty() || id.size() > 64) return false;
    // Reject path traversal characters
    if (id.find('/') != std::string::npos || id.find('\\') != std::string::npos ||
        id.find("..") != std::string::npos) return false;
    // Camera IDs should be simple alphanumeric (e.g. "0", "1", "20")
    for (char c : id) {
        if (!std::isalnum(static_cast<unsigned char>(c))) return false;
    }
    return true;
}

struct CameraCaptureState {
    ACameraManager* manager{nullptr};
    ACameraDevice* device{nullptr};
    AImageReader* imageReader{nullptr};
    ANativeWindow* imageWindow{nullptr};
    ACameraOutputTarget* outputTarget{nullptr};
    ACaptureRequest* captureRequest{nullptr};
    ACameraCaptureSession* captureSession{nullptr};
    ACaptureSessionOutput* sessionOutput{nullptr};
    ACaptureSessionOutputContainer* sessionOutputs{nullptr};

    int width{0};
    int height{0};
    size_t frameSize{0};
    int sensorOrientation{0}; // degrees CW to rotate for correct display
    std::atomic<bool> opened{false};
    std::atomic<bool> streaming{false};
    std::atomic<bool> mirrorFilter{false};
    std::atomic<int> frameCount{0};

    std::unique_ptr<FrameRingBuffer> ring;

    // Full-res still-capture output, separate from the (low-res) preview stream
    // so the preview can run fast while the still is captured at the sensor's
    // largest size on the same device (no re-open → no framing shift).
    // stillReader/stillWindow/stillRing/stillSession are owned by the
    // captureStill() call that registered them; cleanup() may tear them down
    // first if close() wins the race with the frame wait (see captureStill).
    AImageReader* stillReader{nullptr};
    ANativeWindow* stillWindow{nullptr};
    std::unique_ptr<FrameRingBuffer> stillRing;
    std::atomic<bool> stillReady{false};
    ACameraCaptureSession* stillSession{nullptr};
    // Actual dimensions of the last delivered still frame: the HAL may choose
    // a size near (not exactly) the requested reader size, and the ETS facade
    // labels the frame from these when the byte count came up short. Native
    // orientation, like the frame itself. 0 = none delivered yet.
    std::atomic<int> lastStillWidth{0};
    std::atomic<int> lastStillHeight{0};

    // Deferred Promise for hasFrame()
    std::atomic<KVMDeferred*> hasFrameDeferred{nullptr};
    std::mutex mutex;
    std::mutex frameMutex; // Serializes onImageAvailable callbacks

    // Condition variable for frame arrival notification in captureFrame()
    std::mutex captureMutex;
    std::condition_variable captureCond;
    std::atomic<bool> frameReady{false};

    // Cached device list
    struct DeviceInfo {
        std::string id;
        std::string name;
        int position; // 0=unspecified, 1=front, 2=back
    };
    static std::vector<DeviceInfo> cachedDevices;
    static std::mutex cachedDevicesMutex;

    void cleanup() {
        CAM_LOG("cleanup: start");
        opened.store(false);
        streaming.store(false);
        frameReady.store(false);

        auto* d = hasFrameDeferred.exchange(nullptr);
        if (d) d->resolve(d, nullptr, 0);

        captureCond.notify_all();

        if (captureSession) {
            CAM_LOG("cleanup: stopRepeating");
            ACameraCaptureSession_stopRepeating(captureSession);
            CAM_LOG("cleanup: close session");
            ACameraCaptureSession_close(captureSession);
            captureSession = nullptr;
            CAM_LOG("cleanup: session closed");
        }
        if (stillSession) {
            // Close before the device below: the device close frees sessions,
            // and captureStill() skips the close when it sees nullptr here
            // (exactly-one-closer for the shared session).
            ACameraCaptureSession_close(stillSession);
            stillSession = nullptr;
        }
        if (captureRequest) {
            ACaptureRequest_free(captureRequest);
            captureRequest = nullptr;
        }
        if (outputTarget) {
            ACameraOutputTarget_free(outputTarget);
            outputTarget = nullptr;
        }
        if (sessionOutput) {
            ACaptureSessionOutput_free(sessionOutput);
            sessionOutput = nullptr;
        }
        if (sessionOutputs) {
            ACaptureSessionOutputContainer_free(sessionOutputs);
            sessionOutputs = nullptr;
        }
        // Close device first to stop Camera2 callbacks before freeing ImageReader
        if (device) {
            CAM_LOG("cleanup: closing device");
            ACameraDevice_close(device);
            device = nullptr;
            CAM_LOG("cleanup: device closed");
        }
        if (imageWindow) {
            ANativeWindow_release(imageWindow);
            imageWindow = nullptr;
        }
        if (imageReader) {
            CAM_LOG("cleanup: deleting imageReader");
            AImageReader_delete(imageReader);
            imageReader = nullptr;
            CAM_LOG("cleanup: imageReader deleted");
        }
        // Tear the still reader down under frameMutex: onImageAvailable routes
        // by reader identity under that mutex, so no in-flight callback can
        // touch the reader or the ring after this block. Detach the listener
        // first so no new callback arrives either.
        {
            std::lock_guard<std::mutex> stillLock(frameMutex);
            if (stillReader) {
                AImageReader_setImageListener(stillReader, nullptr);
                AImageReader_delete(stillReader);
                stillReader = nullptr;
            }
            if (stillWindow) {
                ANativeWindow_release(stillWindow);
                stillWindow = nullptr;
            }
            stillRing.reset();
            stillReady.store(false);
        }
        if (manager) {
            ACameraManager_delete(manager);
            manager = nullptr;
        }
        if (ring) {
            // Drain any in-flight callback before resetting the ring buffer.
            // onImageAvailable holds frameMutex while writing to the ring.
            std::lock_guard<std::mutex> lock(frameMutex);
            ring->reset();
        }
        CAM_LOG("cleanup: done");
    }

    ~CameraCaptureState() { cleanup(); }
};

std::vector<CameraCaptureState::DeviceInfo> CameraCaptureState::cachedDevices;
std::mutex CameraCaptureState::cachedDevicesMutex;

static void onCameraDisconnected(void* context, ACameraDevice* device) {
    CAM_LOG("Camera disconnected: %p", device);
    auto* s = reinterpret_cast<CameraCaptureState*>(context);
    if (s) s->opened.store(false);
}

static void onCameraError(void* context, ACameraDevice* device, int error) {
    CAM_LOG("Camera error: %p error=%d", device, error);
    auto* s = reinterpret_cast<CameraCaptureState*>(context);
    if (s) s->opened.store(false);
}

// ---------------------------------------------------------------------------
// Device enumeration
// ---------------------------------------------------------------------------

static void refreshDeviceList() {
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    CameraCaptureState::cachedDevices.clear();
    ACameraManager* mgr = ACameraManager_create();
    if (!mgr) return;

    ACameraIdList* ids = nullptr;
    if (ACameraManager_getCameraIdList(mgr, &ids) != ACAMERA_OK || !ids) {
        ACameraManager_delete(mgr);
        return;
    }

    for (int i = 0; i < ids->numCameras; i++) {
        CameraCaptureState::DeviceInfo info;
        info.id = ids->cameraIds[i];
        info.name = "Camera " + std::to_string(i);
        info.position = 0;

        ACameraMetadata* meta = nullptr;
        if (ACameraManager_getCameraCharacteristics(mgr, ids->cameraIds[i], &meta) == ACAMERA_OK) {
            ACameraMetadata_const_entry entry;
            if (ACameraMetadata_getConstEntry(meta, ACAMERA_LENS_FACING, &entry) == ACAMERA_OK) {
                auto facing = static_cast<acamera_metadata_enum_android_lens_facing_t>(entry.data.u8[0]);
                if (facing == ACAMERA_LENS_FACING_FRONT) info.position = 1;
                else if (facing == ACAMERA_LENS_FACING_BACK) info.position = 2;
            }
            ACameraMetadata_free(meta);
        }
        CameraCaptureState::cachedDevices.push_back(info);
    }

    ACameraManager_deleteCameraIdList(ids);
    ACameraManager_delete(mgr);
}

// ---------------------------------------------------------------------------
// Image reader callback
// ---------------------------------------------------------------------------

static void onImageAvailable(void* context, AImageReader* reader) {
    auto* state = reinterpret_cast<CameraCaptureState*>(context);
    if (!state) return;

    // Serialize concurrent callbacks from camera HAL threads (FrameRingBuffer is
    // SPSC — not MPSC-safe without synchronization). Reader routing is inside
    // the critical section too: teardown (captureStill cleanup or full state
    // cleanup) detaches and deletes the still reader under this same mutex, so
    // a callback either sees a live reader/ring pair or drops the frame —
    // never a freed pointer.
    // Narrow scope: only cover the write to shared state, not logging.
    int fc = 0;
    int logWidth = 0, logHeight = 0, logFormat = 0, logRotation = 0;
    size_t logWritten = 0, logRgbaSize = 0;
    {
    std::lock_guard<std::mutex> lock(state->frameMutex);
    // Route to the correct ring/flag: the full-res still reader writes to its
    // own ring, the preview stream to the default ring. Both share the same
    // YUV->RGBA + rotation path below.
    const bool isStill = (reader == state->stillReader);
    // Neither the live preview reader nor the live still reader: this reader
    // belongs to a capture being torn down — its ring is gone, drop the frame.
    if (!isStill && reader != state->imageReader) return;
    // Preview frames require an active stream; a still is captured on its own
    // session and is valid on an open-but-not-streaming device.
    if (!isStill && !state->streaming.load()) return;
    FrameRingBuffer* ring = isStill ? state->stillRing.get() : state->ring.get();
    std::atomic<bool>* readyFlag = isStill ? &state->stillReady : &state->frameReady;

    AImage* image = nullptr;
    media_status_t rc = AImageReader_acquireLatestImage(reader, &image);
    if (rc != AMEDIA_OK || !image) return;

    int32_t width = 0, height = 0;
    AImage_getWidth(image, &width);
    AImage_getHeight(image, &height);

    int32_t format = 0;
    AImage_getFormat(image, &format);

    // Record the still's actual size before any drop decision: the ETS
    // facade needs it even when the frame is only partially consumed.
    if (isStill) {
        state->lastStillWidth.store(width);
        state->lastStillHeight.store(height);
    }

    fc = state->frameCount.fetch_add(1) + 1;

    if (format == AIMAGE_FORMAT_YUV_420_888) {
        uint8_t* yPlane = nullptr; int32_t yLen = 0;
        uint8_t* uPlane = nullptr; int32_t uLen = 0;
        uint8_t* vPlane = nullptr; int32_t vLen = 0;
        int32_t yPixelStride = 0, uvPixelStride = 0;
        int32_t yRowStride = 0, uRowStride = 0, vRowStride = 0;

        AImage_getPlaneData(image, 0, &yPlane, &yLen);
        AImage_getPlaneData(image, 1, &uPlane, &uLen);
        AImage_getPlaneData(image, 2, &vPlane, &vLen);
        AImage_getPlanePixelStride(image, 0, &yPixelStride);
        AImage_getPlanePixelStride(image, 1, &uvPixelStride);
        AImage_getPlaneRowStride(image, 0, &yRowStride);
        AImage_getPlaneRowStride(image, 1, &uRowStride);
        AImage_getPlaneRowStride(image, 2, &vRowStride);

        if (yPlane && uPlane && vPlane && ring) {
            size_t rgbaSize = width * height * 4;

            auto yuvToPixel = [&](int32_t ix, int32_t iy) -> uint32_t {
                int32_t yIdx = iy * yRowStride + ix * yPixelStride;
                int32_t uvRow = iy / 2;
                int32_t uvCol = ix / 2;
                int32_t uIdx = uvRow * uRowStride + uvCol * uvPixelStride;
                int32_t vIdx = uvRow * vRowStride + uvCol * uvPixelStride;
                int Y = yPlane[yIdx];
                int U = uPlane[uIdx] - 128;
                int V = vPlane[vIdx] - 128;
                int R = Y + ((V * 1436) >> 10);
                int G = Y - ((U * 352 + V * 731) >> 10);
                int B = Y + ((U * 1815) >> 10);
                uint8_t r = static_cast<uint8_t>(R < 0 ? 0 : (R > 255 ? 255 : R));
                uint8_t g = static_cast<uint8_t>(G < 0 ? 0 : (G > 255 ? 255 : G));
                uint8_t b = static_cast<uint8_t>(B < 0 ? 0 : (B > 255 ? 255 : B));
                return (uint32_t)r | ((uint32_t)g << 8) | ((uint32_t)b << 16) | (0xFFu << 24);
            };

            // Write RGBA pixels directly into the ring buffer, avoiding
            // an intermediate buffer and memcpy.
            size_t wMask = 0;
            uint8_t* ringBuf = nullptr;
            if (ring->beginDirectWrite(wMask, ringBuf, rgbaSize)) {
                size_t baseW = ring->directWritePos();

                auto putPixel = [&](size_t byteOff, uint32_t pixel) {
                    size_t pos = (baseW + byteOff) & wMask;
                    *reinterpret_cast<uint32_t*>(ringBuf + pos) = pixel;
                };

                int rotation = state->sensorOrientation;
                rotation = ((rotation % 360) + 360) % 360;
                rotation = (rotation / 90) * 90;

                bool flip = state->mirrorFilter.load();

                if (rotation == 90) {
                    int outW = height, outH = width;
                    if (flip) {
                        for (int oy = 0; oy < outH; oy++) {
                            int32_t ix = oy;
                            size_t rowOff = oy * outW;
                            for (int ox = 0; ox < outW; ox++) {
                                putPixel((rowOff + (outW - 1 - ox)) * 4, yuvToPixel(ix, height - 1 - ox));
                            }
                        }
                    } else {
                        for (int oy = 0; oy < outH; oy++) {
                            int32_t ix = oy;
                            size_t rowOff = oy * outW;
                            for (int ox = 0; ox < outW; ox++) {
                                putPixel((rowOff + ox) * 4, yuvToPixel(ix, height - 1 - ox));
                            }
                        }
                    }
                } else if (rotation == 180) {
                    if (flip) {
                        for (int row = 0; row < height; row++) {
                            size_t rowOff = row * width;
                            for (int col = 0; col < width; col++) {
                                putPixel((rowOff + (width - 1 - col)) * 4, yuvToPixel(width - 1 - col, height - 1 - row));
                            }
                        }
                    } else {
                        for (int row = 0; row < height; row++) {
                            size_t rowOff = row * width;
                            for (int col = 0; col < width; col++) {
                                putPixel((rowOff + col) * 4, yuvToPixel(width - 1 - col, height - 1 - row));
                            }
                        }
                    }
                } else if (rotation == 270) {
                    int outW = height, outH = width;
                    if (flip) {
                        for (int oy = 0; oy < outH; oy++) {
                            int32_t ix = width - 1 - oy;
                            size_t rowOff = oy * outW;
                            for (int ox = 0; ox < outW; ox++) {
                                putPixel((rowOff + (outW - 1 - ox)) * 4, yuvToPixel(ix, ox));
                            }
                        }
                    } else {
                        for (int oy = 0; oy < outH; oy++) {
                            int32_t ix = width - 1 - oy;
                            size_t rowOff = oy * outW;
                            for (int ox = 0; ox < outW; ox++) {
                                putPixel((rowOff + ox) * 4, yuvToPixel(ix, ox));
                            }
                        }
                    }
                } else {
                    if (flip) {
                        for (int row = 0; row < height; row++) {
                            size_t rowOff = row * width;
                            for (int col = 0; col < width; col++) {
                                putPixel((rowOff + (width - 1 - col)) * 4, yuvToPixel(col, row));
                            }
                        }
                    } else {
                        for (int row = 0; row < height; row++) {
                            size_t rowOff = row * width;
                            for (int col = 0; col < width; col++) {
                                putPixel((rowOff + col) * 4, yuvToPixel(col, row));
                            }
                        }
                    }
                }

                ring->commitWrite(rgbaSize);
                logWritten = rgbaSize;
                logWidth = width; logHeight = height; logRotation = rotation;
                logRgbaSize = rgbaSize; logFormat = format;
            }
            if (ringBuf) {  // true when beginDirectWrite succeeded
                auto* d = state->hasFrameDeferred.exchange(nullptr);
                if (d) d->resolve(d, nullptr, 0);
                readyFlag->store(true);
                state->captureCond.notify_all();
            }
        }
    } else {
        uint8_t* data = nullptr;
        int32_t dataLen = 0;
        AImage_getPlaneData(image, 0, &data, &dataLen);

        if (data && dataLen > 0 && ring) {
            // Frame-atomic write: drop the frame rather than append a partial
            // blob, which would misalign the ring byte stream (see !983).
            size_t len = static_cast<size_t>(dataLen);
            size_t written = (ring->freeSpace() >= len)
                ? ring->write(data, dataLen) : 0;
            logWritten = written;
            logWidth = width; logHeight = height; logFormat = format;
            if (written > 0) {
                auto* d = state->hasFrameDeferred.exchange(nullptr);
                if (d) d->resolve(d, nullptr, 0);
                readyFlag->store(true);
                state->captureCond.notify_all();
            }
        }
    }

    AImage_delete(image);
    } // frameMutex scope

    // Logging outside the mutex critical section to avoid I/O stalls.
    if (fc % 300 == 1) {
        if (logFormat == AIMAGE_FORMAT_YUV_420_888) {
            CAM_LOG("onImageAvailable #%d: YUV->RGBA %dx%d rot=%d wrote %zu/%zu",
                    fc, logWidth, logHeight, logRotation, logWritten, logRgbaSize);
        } else {
            CAM_LOG("onImageAvailable #%d: format=%d %dx%d wrote %zu", fc, logFormat, logWidth, logHeight, logWritten);
        }
    }
}

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------

static void deleteCapture(CameraCaptureState* s) { delete s; }
KNativePointer impl_CameraCapture_GetFinalizer() {
    return fnPtr<CameraCaptureState>(&deleteCapture);
}
KOALA_INTEROP_DIRECT_0(CameraCapture_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------

KNativePointer impl_CameraCapture_Create() {
    return reinterpret_cast<KNativePointer>(new CameraCaptureState());
}
KOALA_INTEROP_DIRECT_0(CameraCapture_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getDeviceCount()
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetDeviceCount() {
    {
        std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
        if (!CameraCaptureState::cachedDevices.empty()) {
            return static_cast<KInt>(CameraCaptureState::cachedDevices.size());
        }
    }
    refreshDeviceList();
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    return static_cast<KInt>(CameraCaptureState::cachedDevices.size());
}
KOALA_INTEROP_DIRECT_0(CameraCapture_GetDeviceCount, KInt)

// ---------------------------------------------------------------------------
// Interop: getDeviceName(index)
// ---------------------------------------------------------------------------

KStringPtr impl_CameraCapture_GetDeviceName(KInt index) {
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    if (index < 0 || index >= static_cast<KInt>(CameraCaptureState::cachedDevices.size()))
        return KStringPtr("");
    auto& info = CameraCaptureState::cachedDevices[index];
    return KStringPtr(info.name.c_str());
}
KOALA_INTEROP_1(CameraCapture_GetDeviceName, KStringPtr, KInt)

// ---------------------------------------------------------------------------
// Interop: getDevicePosition(index)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetDevicePosition(KInt index) {
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    if (index < 0 || index >= static_cast<KInt>(CameraCaptureState::cachedDevices.size()))
        return 0;
    return CameraCaptureState::cachedDevices[index].position;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetDevicePosition, KInt, KInt)
// ---------------------------------------------------------------------------
// Interop: getMaxWidth(index) / getMaxHeight(index)
// ---------------------------------------------------------------------------

// Largest JPEG/YUV output size the sensor advertises, in its native orientation
// (same convention as open()). 0 when the query fails or no output sizes exist.
static void queryMaxOutputSize(int deviceIndex, int* outW, int* outH) {
    *outW = 0;
    *outH = 0;
    std::string cameraIdStr;
    {
        std::lock_guard<std::mutex> devLock(CameraCaptureState::cachedDevicesMutex);
        if (deviceIndex < 0 || deviceIndex >= static_cast<int>(CameraCaptureState::cachedDevices.size())) return;
        cameraIdStr = CameraCaptureState::cachedDevices[deviceIndex].id;
    }
    ACameraManager* manager = ACameraManager_create();
    if (!manager) return;
    ACameraMetadata* meta = nullptr;
    if (ACameraManager_getCameraCharacteristics(manager, cameraIdStr.c_str(), &meta) == ACAMERA_OK) {
        ACameraMetadata_const_entry entry;
        if (ACameraMetadata_getConstEntry(meta, ACAMERA_SCALER_AVAILABLE_STREAM_CONFIGURATIONS, &entry) == ACAMERA_OK) {
            int64_t maxArea = 0;
            // Each configuration is {format, width, height, isInput} (4 x int32).
            for (uint32_t i = 0; i + 3 < entry.count; i += 4) {
                const int32_t format = entry.data.i32[i];
                const int32_t w = entry.data.i32[i + 1];
                const int32_t h = entry.data.i32[i + 2];
                const int32_t isInput = entry.data.i32[i + 3];
                if (isInput) continue;
                if (format != AIMAGE_FORMAT_JPEG && format != AIMAGE_FORMAT_YUV_420_888) continue;
                const int64_t area = static_cast<int64_t>(w) * h;
                if (area > maxArea) {
                    maxArea = area;
                    *outW = w;
                    *outH = h;
                }
            }
        }
        ACameraMetadata_free(meta);
    }
    ACameraManager_delete(manager);
}

KInt impl_CameraCapture_GetMaxWidth(KInt index) {
    int w = 0, h = 0;
    queryMaxOutputSize(static_cast<int>(index), &w, &h);
    return static_cast<KInt>(w);
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxWidth, KInt, KInt)

KInt impl_CameraCapture_GetMaxHeight(KInt index) {
    int w = 0, h = 0;
    queryMaxOutputSize(static_cast<int>(index), &w, &h);
    return static_cast<KInt>(h);
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxHeight, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: open(deviceIndex, width, height)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_Open(KNativePointer self, KInt deviceIndex, KInt width, KInt height) {
    CAM_LOG("Open: self=%p idx=%d %dx%d", self, deviceIndex, width, height);
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) { CAM_LOG("Open: null state"); return -1; }

    std::lock_guard<std::mutex> lock(s->mutex);
    if (s->opened.load()) { CAM_LOG("Open: already opened"); return -1; }

    if (deviceIndex < 0) { CAM_LOG("Open: negative index"); return -1; }
    {
        std::lock_guard<std::mutex> devLock(CameraCaptureState::cachedDevicesMutex);
        if (deviceIndex >= static_cast<KInt>(CameraCaptureState::cachedDevices.size())) {
            CAM_LOG("Open: index %d out of range (size=%zu)", deviceIndex, CameraCaptureState::cachedDevices.size());
            return -1;
        }
    }

    std::string cameraIdStr;
    {
        std::lock_guard<std::mutex> devLock(CameraCaptureState::cachedDevicesMutex);
        cameraIdStr = CameraCaptureState::cachedDevices[deviceIndex].id;
    }
    CAM_LOG("Open: cameraId='%s'", cameraIdStr.c_str());
    if (!isValidCameraId(cameraIdStr)) { CAM_LOG("Open: invalid camera ID"); return -1; }

    s->manager = ACameraManager_create();
    if (!s->manager) { CAM_LOG("Open: failed to create ACameraManager"); return -1; }

    const char* cameraId = cameraIdStr.c_str();
    ACameraDevice_StateCallbacks callbacks = {
        .context = s,
        .onDisconnected = onCameraDisconnected,
        .onError = onCameraError,
    };
    auto rc = ACameraManager_openCamera(s->manager, cameraId, &callbacks, &s->device);
    CAM_LOG("Open: ACameraManager_openCamera returned %d", (int)rc);
    if (rc != ACAMERA_OK) {
        s->cleanup();
        return -1;
    }

    s->width = width;
    s->height = height;
    s->frameSize = static_cast<size_t>(width) * height * 4; // RGBA_8888

    // Read sensor orientation
    ACameraMetadata* meta = nullptr;
    if (ACameraManager_getCameraCharacteristics(s->manager, cameraId, &meta) == ACAMERA_OK) {
        ACameraMetadata_const_entry entry;
        if (ACameraMetadata_getConstEntry(meta, ACAMERA_SENSOR_ORIENTATION, &entry) == ACAMERA_OK) {
            s->sensorOrientation = entry.data.i32[0];
        }
        ACameraMetadata_free(meta);
    }
    CAM_LOG("Open: sensorOrientation=%d", s->sensorOrientation);

    // Swap stored dimensions for 90/270° rotation so getWidth/getHeight reflect output
    if (s->sensorOrientation == 90 || s->sensorOrientation == 270) {
        std::swap(s->width, s->height);
    }

    // Create ImageReader for YUV_420_888 frames (universally supported by Camera2)
    // RGBA_8888 is NOT supported as camera output on most devices
    auto mrc = AImageReader_new(width, height, AIMAGE_FORMAT_YUV_420_888, 2, &s->imageReader);
    CAM_LOG("Open: AImageReader_new(%d,%d,YUV_420_888) returned %d", width, height, (int)mrc);
    if (mrc != AMEDIA_OK) {
        s->cleanup();
        return -1;
    }

    AImageReader_ImageListener listener{.context = s, .onImageAvailable = onImageAvailable};
    AImageReader_setImageListener(s->imageReader, &listener);

    AImageReader_getWindow(s->imageReader, &s->imageWindow);
    ANativeWindow_acquire(s->imageWindow);

    // Apply default buffer transform (0 = no flip) — toggled via setMirrorFilter
    ANativeWindow_setBuffersTransform(s->imageWindow, 0);

    s->ring = std::make_unique<FrameRingBuffer>(s->frameSize * 2);
    s->opened.store(true);
    CAM_LOG("Open: success");
    return 0;
}
KOALA_INTEROP_DIRECT_4(CameraCapture_Open, KInt, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: close()
// ---------------------------------------------------------------------------

void impl_CameraCapture_Close(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    s->cleanup();
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_Close, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: isOpen()
// ---------------------------------------------------------------------------

KBoolean impl_CameraCapture_IsOpen(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->opened.load() : false;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_IsOpen, KBoolean, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: captureStill(output, capacity, stillWidth, stillHeight)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_CaptureStill(KNativePointer self, KNativePointer output, KInt capacity, KInt stillWidth, KInt stillHeight) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->opened.load() || !s->device || stillWidth <= 0 || stillHeight <= 0) return -1;

    // One-shot capture objects. The reader/window/ring/session are registered
    // in the state so a concurrent close() can tear them down if it wins the
    // race with the frame wait below; the ownership checks in the teardown
    // block make that race safe.
    AImageReader* reader = nullptr;
    ACaptureSessionOutputContainer* outputs = nullptr;
    ACaptureSessionOutput* sessionOut = nullptr;
    ACameraOutputTarget* target = nullptr;
    ACaptureRequest* request = nullptr;
    ACameraCaptureSession* session = nullptr;
    ANativeWindow* window = nullptr;
    KInt result = -1;

    std::unique_lock<std::mutex> lock(s->mutex);
    // Serialize still captures: the state's still* fields are owned by
    // whichever capture registered them.
    if (s->stillReader) { CAM_LOG("CaptureStill: already in progress"); return -1; }

    // Create a full-res still ImageReader on the already-open device, with its
    // own ring. The low-res preview stream keeps running while the still is
    // captured at the sensor's largest size on the same crop — no camera
    // re-open, so the still matches the framed view.
    if (AImageReader_new(stillWidth, stillHeight, AIMAGE_FORMAT_YUV_420_888, 2, &reader) != AMEDIA_OK) return -1;
    AImageReader_getWindow(reader, &window);
    ANativeWindow_acquire(window);
    ANativeWindow_setBuffersTransform(window, 0);

    s->stillReader = reader;
    s->stillWindow = window;
    // ×2 the frame size: the SPSC ring needs one frame of slack for a full
    // beginDirectWrite to always succeed.
    s->stillRing = std::make_unique<FrameRingBuffer>(static_cast<size_t>(stillWidth) * stillHeight * 4 * 2);
    s->stillReady.store(false);
    s->lastStillWidth.store(0);
    s->lastStillHeight.store(0);

    AImageReader_ImageListener listener{.context = s, .onImageAvailable = onImageAvailable};
    AImageReader_setImageListener(reader, &listener);

    if (ACaptureSessionOutputContainer_create(&outputs) != ACAMERA_OK) goto teardown;
    if (ACaptureSessionOutput_create(window, &sessionOut) != ACAMERA_OK) goto teardown;
    ACaptureSessionOutputContainer_add(outputs, sessionOut);
    ACameraOutputTarget_create(window, &target);
    ACameraDevice_createCaptureRequest(s->device, TEMPLATE_STILL_CAPTURE, &request);
    ACaptureRequest_addTarget(request, target);

    {
        ACameraCaptureSession_stateCallbacks sessionCallbacks{};
        if (ACameraDevice_createCaptureSession(s->device, outputs, &sessionCallbacks, &session) != ACAMERA_OK) goto teardown;
        s->stillSession = session;
    }

    ACameraCaptureSession_capture(session, nullptr, 1, &request, nullptr);

    // Wait for the still frame without holding the state mutex, so close()/
    // startStream()/stopStream() are not blocked for the whole wait on a
    // stalled HAL. If close() runs while we wait, cleanup() tears our
    // reader/ring/session down and `opened` going false wakes this wait.
    lock.unlock();
    {
        std::unique_lock<std::mutex> lk(s->captureMutex);
        s->captureCond.wait_for(lk, std::chrono::seconds(5), [s]() {
            return s->stillReady.load() || !s->opened.load();
        });
    }
    lock.lock();

    // Read only if the state's still reader is still ours — after a racing
    // close() the ring is gone and the frame is lost by definition.
    if (s->stillReader == reader && s->stillReady.load() && s->stillRing) {
        size_t avail = s->stillRing->available();
        if (avail > 0) {
            size_t toRead = std::min(static_cast<size_t>(capacity), avail);
            result = static_cast<KInt>(s->stillRing->read(reinterpret_cast<uint8_t*>(output), toRead));
        }
    }

teardown:
    // Teardown under frameMutex: onImageAvailable routes by reader identity
    // under that mutex, so after this block no in-flight callback can touch
    // the reader or the ring. Ownership-checked: if close() already tore them
    // down (stillReader no longer ours), it also released them — skip.
    if (s->stillReader == reader) {
        std::lock_guard<std::mutex> frameLock(s->frameMutex);
        AImageReader_setImageListener(reader, nullptr);
        s->stillReader = nullptr;
        if (s->stillWindow) { ANativeWindow_release(s->stillWindow); s->stillWindow = nullptr; }
        AImageReader_delete(reader);
        s->stillRing.reset();
        s->stillReady.store(false);
    }
    // Exactly-one closer for the session: cleanup() may have beaten us to it
    // (and a device close frees sessions, so never close twice).
    if (session && s->stillSession == session) {
        s->stillSession = nullptr;
        ACameraCaptureSession_close(session);
    }
    if (request) ACaptureRequest_free(request);
    if (target) ACameraOutputTarget_free(target);
    if (sessionOut) ACaptureSessionOutput_free(sessionOut);
    if (outputs) ACaptureSessionOutputContainer_free(outputs);
    return result;
}
KOALA_INTEROP_DIRECT_5(CameraCapture_CaptureStill, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: startStream()
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_StartStream(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->opened.load() || !s->device) { CAM_LOG("StartStream: invalid state"); return -1; }

    std::lock_guard<std::mutex> lock(s->mutex);

    auto rc = ACaptureSessionOutputContainer_create(&s->sessionOutputs);
    CAM_LOG("StartStream: ACaptureSessionOutputContainer_create=%d", (int)rc);
    if (rc != ACAMERA_OK) return -1;

    rc = ACaptureSessionOutput_create(s->imageWindow, &s->sessionOutput);
    CAM_LOG("StartStream: ACaptureSessionOutput_create=%d", (int)rc);
    if (rc != ACAMERA_OK) return -1;

    ACaptureSessionOutputContainer_add(s->sessionOutputs, s->sessionOutput);

    ACameraOutputTarget_create(s->imageWindow, &s->outputTarget);
    rc = ACameraDevice_createCaptureRequest(s->device, TEMPLATE_PREVIEW, &s->captureRequest);
    CAM_LOG("StartStream: createCaptureRequest=%d", (int)rc);
    if (rc != ACAMERA_OK) return -1;

    ACaptureRequest_addTarget(s->captureRequest, s->outputTarget);

    ACameraCaptureSession_stateCallbacks sessionCallbacks{};
    rc = ACameraDevice_createCaptureSession(s->device, s->sessionOutputs, &sessionCallbacks, &s->captureSession);
    CAM_LOG("StartStream: createCaptureSession=%d", (int)rc);
    if (rc != ACAMERA_OK) return -1;

    rc = ACameraCaptureSession_setRepeatingRequest(s->captureSession, nullptr, 1, &s->captureRequest, nullptr);
    CAM_LOG("StartStream: setRepeatingRequest=%d", (int)rc);
    if (rc != ACAMERA_OK) return -1;

    s->streaming.store(true);
    CAM_LOG("StartStream: success");
    return 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_StartStream, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: readFrame(output, capacity)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_ReadFrame(KNativePointer self, KNativePointer output, KInt capacity) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->ring || !output || capacity <= 0) return -1;

    // Only return data when a complete frame is available.
    // Partial frames produce split/stitched images and must be rejected.
    if (s->ring->available() < static_cast<size_t>(s->frameSize)) return 0;

    // Drain stale frames: skip all but the most recent complete frame.
    // Without this, readFrame is FIFO — if 3 frames are queued, we'd render
    // the oldest one (~100ms stale at 30fps). Draining eliminates queuing latency.
    while (s->ring->available() >= static_cast<size_t>(s->frameSize) * 2) {
        uint8_t discard[4096];
        size_t remaining = s->frameSize;
        while (remaining > 0) {
            size_t chunk = std::min(remaining, sizeof(discard));
            s->ring->read(discard, chunk);
            remaining -= chunk;
        }
    }

    auto* out = reinterpret_cast<uint8_t*>(output);
    size_t toRead = std::min(static_cast<size_t>(capacity), static_cast<size_t>(s->frameSize));
    return static_cast<KInt>(s->ring->read(out, toRead));
}
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadFrame, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: stopStream()
// ---------------------------------------------------------------------------

void impl_CameraCapture_StopStream(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    CAM_LOG("StopStream: start");

    std::lock_guard<std::mutex> lock(s->mutex);
    s->streaming.store(false);
    auto* d = s->hasFrameDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);

    if (s->captureSession) {
        CAM_LOG("StopStream: stopRepeating");
        ACameraCaptureSession_stopRepeating(s->captureSession);
        CAM_LOG("StopStream: close session");
        ACameraCaptureSession_close(s->captureSession);
        s->captureSession = nullptr;
        CAM_LOG("StopStream: session closed");
    }
    if (s->captureRequest) { ACaptureRequest_free(s->captureRequest); s->captureRequest = nullptr; }
    if (s->outputTarget) { ACameraOutputTarget_free(s->outputTarget); s->outputTarget = nullptr; }
    if (s->sessionOutput) { ACaptureSessionOutput_free(s->sessionOutput); s->sessionOutput = nullptr; }
    if (s->sessionOutputs) { ACaptureSessionOutputContainer_free(s->sessionOutputs); s->sessionOutputs = nullptr; }
    if (s->ring) {
        // Drain any in-flight callback before resetting the ring buffer.
        // onImageAvailable holds frameMutex while writing to the ring.
        std::lock_guard<std::mutex> lock(s->frameMutex);
        s->ring->reset();
    }
    CAM_LOG("StopStream: done");
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_StopStream, KNativePointer)

void impl_CameraCapture_SetMirrorFilter(KNativePointer self, KBoolean mirrored) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    s->mirrorFilter.store(mirrored);
}
KOALA_INTEROP_DIRECT_V2(CameraCapture_SetMirrorFilter, KNativePointer, KBoolean)

// ---------------------------------------------------------------------------
// Interop: hasFrame() - Deferred Promise pattern
// ---------------------------------------------------------------------------

KVMObjectHandle impl_CameraCapture_HasFrame(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return nullptr;
    KVMObjectHandle result = nullptr;

    auto* current = s->hasFrameDeferred.exchange(nullptr);
    if (current) current->reject(current, "Superseded");

    if (s->ring && s->ring->available() > 0) {
        KVMDeferred* deferred = CreateDeferred(vmContext, &result);
        deferred->resolve(deferred, nullptr, 0);
        return result;
    }

    KVMDeferred* deferred = CreateDeferred(vmContext, &result);
    s->hasFrameDeferred.store(deferred);
    return result;
}
KOALA_INTEROP_CTX_1(CameraCapture_HasFrame, KVMObjectHandle, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: unblockHasFrame()
// ---------------------------------------------------------------------------

void impl_CameraCapture_UnblockHasFrame(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    auto* d = s->hasFrameDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_UnblockHasFrame, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getWidth(), getHeight(), getLastStillWidth/Height()
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetWidth(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->width : 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetWidth, KInt, KNativePointer)

KInt impl_CameraCapture_GetHeight(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->height : 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetHeight, KInt, KNativePointer)

KInt impl_CameraCapture_GetLastStillWidth(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->lastStillWidth.load() : 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetLastStillWidth, KInt, KNativePointer)

KInt impl_CameraCapture_GetLastStillHeight(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->lastStillHeight.load() : 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetLastStillHeight, KInt, KNativePointer)

KBoolean impl_CameraCapture_IsValidDevicePath(const KStringPtr& path) {
    if (!path.c_str()) return false;
    return strlen(path.c_str()) > 0;
}
KOALA_INTEROP_1(CameraCapture_IsValidDevicePath, KBoolean, KStringPtr)

// ---------------------------------------------------------------------------
// Interop: Y-plane access (Android)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_ReadYPlane(KNativePointer, KNativePointer, KInt) { return 0; }
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadYPlane, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_CameraCapture_GetYStride(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetYStride, KInt, KNativePointer)

KBoolean impl_CameraCapture_HasYuv(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(CameraCapture_HasYuv, KBoolean, KNativePointer)

#elif defined(KOALA_LINUX) || defined(KOALA_MACOS) // Linux / macOS desktop: ffmpeg-based capture

#include <dirent.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <cerrno>
#include <cstdint>
#include <ctime>
#include <vector>
#include <string>
#include <atomic>
#include <mutex>
#include <algorithm>
#include <cctype>
#include <csignal>
#include <poll.h>
#include <sys/wait.h>

#define CAM_LOG(fmt, ...) fprintf(stderr, "[CameraNative] " fmt "\n", ##__VA_ARGS__)

// fork/exec `sh -c cmd` with its stdout piped back to us. Unlike popen() this
// hands back the child pid — required so a wedged stream can be SIGKILLed
// before being waited on (popen+pclose would block the UI thread on a stuck
// child). The child keeps stderr, so ffmpeg diagnostics reach the app log.
static bool spawnStreamPipe(const std::string& cmd, int& outFd, pid_t& outPid) {
    int fds[2];
    if (pipe(fds) != 0) return false;
    const pid_t pid = fork();
    if (pid < 0) {
        close(fds[0]);
        close(fds[1]);
        return false;
    }
    if (pid == 0) {
        close(fds[0]);
        dup2(fds[1], STDOUT_FILENO);
        close(fds[1]);
        execl("/bin/sh", "sh", "-c", cmd.c_str(), static_cast<char*>(nullptr));
        _exit(127);
    }
    close(fds[1]);
    outFd = fds[0];
    outPid = pid;
    return true;
}

// readFrame() waits at most this long for the first byte of a frame (the pipe
// keeps undelivered bytes, so a short wait only adds latency, never tears the
// stream) and this much longer per call to finish a partially-received frame.
static const int READ_WAIT_MS = 20;
static const int READ_CARRY_WAIT_MS = 150;
// A partially-received frame stuck for longer than this means the pipe itself
// is wedged mid-frame: report the stream dead instead of carrying forever.
static const int64_t CARRY_STUCK_MS = 2000;
// A real sensor emits per-frame noise, so consecutive bit-identical sampled
// bytes mean the pipe is re-delivering one frozen frame (observed in the wild
// as minutes of identical frames). The limit is deliberately generous — with
// 256 sampled bytes a still-but-live scene still varies somewhere, while any
// real wedge (which persists indefinitely) is caught within ~10 s at 30 fps.
static const size_t FROZEN_SAMPLE_BYTES = 256;
static const size_t FROZEN_FRAME_LIMIT = 300;

static int64_t nowMs() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return static_cast<int64_t>(ts.tv_sec) * 1000 + ts.tv_nsec / 1000000;
}

struct CameraCaptureState {
    std::string devicePath;
    int width{0};
    int height{0};
    size_t frameSize{0};
    std::atomic<bool> opened{false};
    std::atomic<bool> streaming{false};

    // Streaming state
    int streamFd{-1};
    bool mirrorFilter{true}; // default hflip on = un-mirrored view
    pid_t streamPid{0};
    std::mutex mutex;

    // Partial frame carried across readFrame() calls: bytes pulled from the
    // pipe must never be dropped mid-frame (that would permanently desync the
    // raw byte stream), so a timeout with a partial frame keeps it for the
    // next call. carrySinceMs stamps when the carry went non-empty so a frame
    // stuck mid-delivery can be declared a dead stream.
    std::vector<uint8_t> frameCarry;
    int64_t carrySinceMs{0};
    // Frozen-frame watchdog sample (see FROZEN_FRAME_LIMIT).
    uint8_t lastSample[FROZEN_SAMPLE_BYTES]{};
    bool hasLastSample{false};
    size_t frozenFrames{0};

    ~CameraCaptureState() { cleanup(); }

    void cleanup() {
        stopStreamInternal();
        opened.store(false);
    }

    void resetStreamWatch() {
        frameCarry.clear();
        carrySinceMs = 0;
        hasLastSample = false;
        frozenFrames = 0;
    }

    // Bytes sampled at sixteen evenly spread offsets — enough sensor coverage
    // that a live-but-still frame is never bit-identical to its predecessor,
    // while costing one memcmp per delivered frame. Offsets are clamped to the
    // DELIVERED byte count: a caller buffer smaller than the native frame
    // (toRead = min(capacity, frameSize)) must never be sampled past its end.
    void sampleFrame(const uint8_t* frame, size_t deliveredBytes, uint8_t out[FROZEN_SAMPLE_BYTES]) const {
        const size_t chunk = 16;
        const size_t count = FROZEN_SAMPLE_BYTES / chunk;
        if (deliveredBytes < chunk) {
            memset(out, 0, FROZEN_SAMPLE_BYTES);
            return;
        }
        for (size_t i = 0; i < count; i++) {
            const size_t offset = std::min(frameSize * (i + 1) / (count + 1), deliveredBytes - chunk);
            memcpy(out + i * chunk, frame + offset, chunk);
        }
    }

    void stopStreamInternal() {
        streaming.store(false);
        // Kill before closing/reaping: pclose() on a wedged-but-alive child
        // blocks until the child exits, which would hang the caller (the UI
        // thread) — the exact failure this hardening removes. SIGKILL first,
        // then a bounded WNOHANG reap loop.
        if (streamPid > 0) {
            kill(streamPid, SIGKILL);
            for (int i = 0; i < 100; i++) {
                if (waitpid(streamPid, nullptr, WNOHANG) == streamPid) break;
                usleep(1000);
            }
            streamPid = 0;
        }
        if (streamFd >= 0) {
            close(streamFd);
            streamFd = -1;
        }
        resetStreamWatch();
    }

    // Build ffmpeg command for streaming (30 fps) or single-frame capture.
    // Single-frame captures may pass an explicit output size (a still can
    // exceed the negotiated preview size); 0 keeps the negotiated size.
    // nativeSize adds the input-side -video_size option so the still is read
    // off the sensor at that size (real pixels); without it the device opens
    // at its default size and the scale filter merely resizes — callers use
    // the fallback only when the device rejects the requested size.
    std::string buildFfmpegCmd(bool singleFrame, int outWidth = 0, int outHeight = 0, bool nativeSize = true) const {
        char cmd[512];
        if (singleFrame) {
            const int stillWidth = outWidth > 0 ? outWidth : width;
            const int stillHeight = outHeight > 0 ? outHeight : height;
            char sizeOpt[48];
            if (nativeSize) snprintf(sizeOpt, sizeof(sizeOpt), "-video_size %dx%d ", stillWidth, stillHeight);
            else sizeOpt[0] = '\0';
#ifdef KOALA_LINUX
            snprintf(cmd, sizeof(cmd),
                "ffmpeg -f v4l2 %s-i %s -frames:v 1 -vf scale=%d:%d%s -f rawvideo -pix_fmt rgba pipe:1 2>/dev/null",
                sizeOpt, devicePath.c_str(), stillWidth, stillHeight,
                mirrorFilter ? ",hflip" : "");
#else // KOALA_MACOS
            snprintf(cmd, sizeof(cmd),
                "ffmpeg -f avfoundation %s-i \"%s\" -frames:v 1 -vf scale=%d:%d%s -f rawvideo -pix_fmt rgba pipe:1 2>/dev/null",
                sizeOpt, devicePath.c_str(), stillWidth, stillHeight,
                mirrorFilter ? ",hflip" : "");
#endif
        } else {
#ifdef KOALA_LINUX
            snprintf(cmd, sizeof(cmd),
                "ffmpeg -f v4l2 -framerate 30 -video_size %dx%d -i %s -vf scale=%d:%d%s -f rawvideo -pix_fmt rgba pipe:1 2>/dev/null",
                width, height, devicePath.c_str(), width, height,
                mirrorFilter ? ",hflip" : "");
#else // KOALA_MACOS
            snprintf(cmd, sizeof(cmd),
                "ffmpeg -f avfoundation -framerate 30 -video_size %dx%d -i \"%s\" -vf scale=%d:%d%s -f rawvideo -pix_fmt rgba pipe:1 2>/dev/null",
                width, height, devicePath.c_str(), width, height,
                mirrorFilter ? ",hflip" : "");
#endif
        }
        return std::string(cmd);
    }
};

#ifdef KOALA_LINUX
#include <linux/videodev2.h>

// Validate /dev/videoN format
static bool isValidDevicePathStr(const std::string& path) {
    if (path.size() < 10 || path.size() > 20) return false;
    if (path.substr(0, 10) != "/dev/video") return false;
    std::string suffix = path.substr(10);
    if (suffix.empty()) return false;
    for (char c : suffix) {
        if (c < '0' || c > '9') return false;
    }
    return true;
}

// Enumerate /dev/video* devices
static std::vector<std::string> enumerateVideoDevices() {
    std::vector<std::string> devices;
    DIR* dir = opendir("/dev");
    if (!dir) return devices;
    struct dirent* entry;
    while ((entry = readdir(dir)) != nullptr) {
        std::string name(entry->d_name);
        if (name.size() > 5 && name.substr(0, 5) == "video") {
            std::string suffix = name.substr(5);
            bool allDigits = !suffix.empty();
            for (char c : suffix) {
                if (c < '0' || c > '9') { allDigits = false; break; }
            }
            if (allDigits) {
                std::string fullPath = std::string("/dev/") + name;
                struct stat st;
                if (stat(fullPath.c_str(), &st) == 0 && S_ISCHR(st.st_mode)) {
                    devices.push_back(fullPath);
                }
            }
        }
    }
    closedir(dir);
    std::sort(devices.begin(), devices.end());
    return devices;
}

// Largest frame size the V4L2 device advertises across all pixel formats (the
// still-capture ceiling for captureStill's -video_size negotiation). Discrete
// enums pick the size with the most pixels; stepwise/continuous ranges report
// their maximum. The size pair stays consistent (both values from one
// advertised size) so callers can request it verbatim. Returns false when the
// device cannot be queried.
static bool queryMaxFrameSize(const std::string& path, uint32_t* maxWidth, uint32_t* maxHeight) {
    const int fd = open(path.c_str(), O_RDONLY | O_NONBLOCK);
    if (fd < 0) return false;
    bool found = false;
    uint64_t bestPixels = 0;
    for (int formatIndex = 0;; formatIndex++) {
        v4l2_fmtdesc format{};
        format.index = formatIndex;
        format.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
        if (ioctl(fd, VIDIOC_ENUM_FMT, &format) != 0) break;
        for (int sizeIndex = 0;; sizeIndex++) {
            v4l2_frmsizeenum size{};
            size.index = sizeIndex;
            size.pixel_format = format.pixelformat;
            if (ioctl(fd, VIDIOC_ENUM_FRAMESIZES, &size) != 0) break;
            uint32_t width = 0;
            uint32_t height = 0;
            bool lastEntry = true;
            if (size.type == V4L2_FRMSIZE_TYPE_DISCRETE) {
                width = size.discrete.width;
                height = size.discrete.height;
                lastEntry = false; // more discrete entries may follow
            } else {
                // Stepwise/continuous ranges answer everything at index 0.
                width = size.stepwise.max_width;
                height = size.stepwise.max_height;
            }
            if (width > 0 && height > 0 && static_cast<uint64_t>(width) * height > bestPixels) {
                bestPixels = static_cast<uint64_t>(width) * height;
                *maxWidth = width;
                *maxHeight = height;
                found = true;
            }
            if (lastEntry) break;
        }
    }
    close(fd);
    return found;
}
#else // KOALA_MACOS
// macOS: accept any non-empty ffmpeg device identifier
static bool isValidDevicePathStr(const std::string& path) {
    return !path.empty() && path.size() < 256;
}

// Enumerate cameras via ffmpeg avfoundation listing
static std::vector<std::string> enumerateVideoDevices() {
    std::vector<std::string> devices;
    // List AVFoundation video devices, skip audio and screen capture
    const char* cmd = "ffmpeg -f avfoundation -list_devices true -i \"\" 2>&1";
    FILE* pipe = popen(cmd, "r");
    if (!pipe) return devices;
    char buf[512];
    bool inVideo = false;
    while (fgets(buf, sizeof(buf), pipe)) {
        std::string line(buf);
        if (line.find("AVFoundation video devices:") != std::string::npos) { inVideo = true; continue; }
        if (line.find("AVFoundation audio devices:") != std::string::npos) break;
        if (!inVideo) continue;
        if (line.find("Capture screen") != std::string::npos) continue;
        // Parse: [AVFoundation indev @ ...] [N] Device Name
        size_t pos = line.find("] [");
        if (pos != std::string::npos) {
            size_t close = line.find("] ", pos + 3);
            if (close != std::string::npos) {
                std::string name = line.substr(close + 2);
                while (!name.empty() && (name.back() == '\n' || name.back() == '\r'))
                    name.pop_back();
                if (!name.empty()) devices.push_back(name);
            }
        }
    }
    pclose(pipe);
    // Fallback: if listing failed, use numeric indices
    if (devices.empty()) {
        devices.push_back("0");
        devices.push_back("1");
    }
    return devices;
}
#endif

// Overall budget for a single-frame ffmpeg capture. A healthy capture takes
// well under a second; the deadline only bounds a wedged device or a hung
// ffmpeg, which the popen+fread original blocked on forever (fread cannot be
// timed out and pclose waits for the child).
static const int64_t FFMPEG_CAPTURE_DEADLINE_MS = 15000;

// Execute ffmpeg and read output into buffer. Returns bytes written, or -1 on
// error/timeout. Spawned via spawnStreamPipe (it hands back the pid, popen
// does not) so a wedged child can be SIGKILLed before a bounded reap, exactly
// like stopStreamInternal. The child's exit status decides only when it
// closed the pipe early: a full buffer is complete data regardless of how the
// child ended.
static int execFfmpegToBuffer(const std::string& cmd, uint8_t* output, int capacity) {
    int streamFd = -1;
    pid_t childPid = 0;
    if (!spawnStreamPipe(cmd, streamFd, childPid)) return -1;
    int totalRead = 0;
    bool timedOut = false;
    const int64_t deadline = nowMs() + FFMPEG_CAPTURE_DEADLINE_MS;
    while (totalRead < capacity) {
        const int64_t remaining = deadline - nowMs();
        if (remaining <= 0) { timedOut = true; break; }
        struct pollfd polled{.fd = streamFd, .events = POLLIN, .revents = 0};
        const int ready = poll(&polled, 1, static_cast<int>(remaining));
        if (ready < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (ready == 0) { timedOut = true; break; }
        if (polled.revents & (POLLERR | POLLNVAL)) break;
        if (polled.revents & (POLLIN | POLLHUP)) {
            const ssize_t bytesRead = read(streamFd, output + totalRead, static_cast<size_t>(capacity - totalRead));
            if (bytesRead < 0) {
                if (errno == EINTR) continue;
                break;
            }
            if (bytesRead == 0) break; // EOF: ffmpeg closed its stdout
            totalRead += static_cast<int>(bytesRead);
        }
    }
    // SIGKILL is a no-op on an already-exited child; it stops a wedged one
    // from writing more into the pipe nobody drains anymore.
    kill(childPid, SIGKILL);
    int status = 0;
    bool reaped = false;
    for (int i = 0; i < 100; i++) {
        const pid_t waited = waitpid(childPid, &status, WNOHANG);
        if (waited == childPid) { reaped = true; break; }
        if (waited < 0) break;
        usleep(1000);
    }
    close(streamFd);
    if (timedOut) {
        CAM_LOG("execFfmpegToBuffer: timed out after %dms", (int)FFMPEG_CAPTURE_DEADLINE_MS);
        return -1;
    }
    // Full buffer = complete frame even if the child was killed mid-exit;
    // anything less must come from a clean child exit to be trusted.
    if (totalRead >= capacity) return totalRead;
    if (!reaped || !WIFEXITED(status) || WEXITSTATUS(status) != 0) return -1;
    return totalRead;
}

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------

static void deleteCapture(CameraCaptureState* s) { delete s; }
KNativePointer impl_CameraCapture_GetFinalizer() {
    return fnPtr<CameraCaptureState>(&deleteCapture);
}
KOALA_INTEROP_DIRECT_0(CameraCapture_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------

KNativePointer impl_CameraCapture_Create() {
    return reinterpret_cast<KNativePointer>(new CameraCaptureState());
}
KOALA_INTEROP_DIRECT_0(CameraCapture_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getDeviceCount()
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetDeviceCount() {
    return static_cast<KInt>(enumerateVideoDevices().size());
}
KOALA_INTEROP_DIRECT_0(CameraCapture_GetDeviceCount, KInt)

// ---------------------------------------------------------------------------
// Interop: getDeviceName(index)
// ---------------------------------------------------------------------------

KStringPtr impl_CameraCapture_GetDeviceName(KInt index) {
    auto devices = enumerateVideoDevices();
    if (index < 0 || index >= static_cast<KInt>(devices.size()))
        return KStringPtr("");
    return KStringPtr(devices[index].c_str());
}
KOALA_INTEROP_1(CameraCapture_GetDeviceName, KStringPtr, KInt)

// ---------------------------------------------------------------------------
// Interop: getDevicePosition(index)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetDevicePosition(KInt) {
    return 0; // UNSPECIFIED for desktop cameras
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetDevicePosition, KInt, KInt)

// Largest advertised sensor size, the ceiling captureStill can negotiate.
// macOS returns 0: avfoundation size enumeration via the ffmpeg CLI is not
// practical, so callers fall back to the opened preview size.
// Cached per enumeration index: the ETS facade asks width and height as two
// separate calls, and an uncached answer re-runs device enumeration (a
// shell-out) plus the V4L2 size ioctls twice. Mutable globals justified:
// keyed by device index and shared by all capture instances, not instance
// state; entries live for the process (the desktop device set is static);
// guarded by cachedDeviceMaxSizeMutex. Only successful queries are cached.
static std::mutex cachedDeviceMaxSizeMutex;
static std::unordered_map<int, std::pair<uint32_t, uint32_t>> cachedDeviceMaxSize;

static bool queryDeviceMaxSize(KInt index, uint32_t* maxWidth, uint32_t* maxHeight) {
#ifdef KOALA_LINUX
    {
        std::lock_guard<std::mutex> lock(cachedDeviceMaxSizeMutex);
        auto cached = cachedDeviceMaxSize.find(index);
        if (cached != cachedDeviceMaxSize.end()) {
            *maxWidth = cached->second.first;
            *maxHeight = cached->second.second;
            return true;
        }
    }
    auto devices = enumerateVideoDevices();
    if (index < 0 || index >= static_cast<KInt>(devices.size())) return false;
    if (!queryMaxFrameSize(devices[index], maxWidth, maxHeight)) return false;
    {
        std::lock_guard<std::mutex> lock(cachedDeviceMaxSizeMutex);
        cachedDeviceMaxSize[index] = { *maxWidth, *maxHeight };
    }
    return true;
#else
    (void)index;
    (void)maxWidth;
    (void)maxHeight;
    return false;
#endif
}

KInt impl_CameraCapture_GetMaxWidth(KInt index) {
    uint32_t maxWidth = 0;
    uint32_t maxHeight = 0;
    if (!queryDeviceMaxSize(index, &maxWidth, &maxHeight)) return 0;
    return static_cast<KInt>(maxWidth);
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxWidth, KInt, KInt)

KInt impl_CameraCapture_GetMaxHeight(KInt index) {
    uint32_t maxWidth = 0;
    uint32_t maxHeight = 0;
    if (!queryDeviceMaxSize(index, &maxWidth, &maxHeight)) return 0;
    return static_cast<KInt>(maxHeight);
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxHeight, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: open(deviceIndex, width, height)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_Open(KNativePointer self, KInt deviceIndex, KInt width, KInt height) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return -1;
    std::lock_guard<std::mutex> lock(s->mutex);
    if (s->opened.load()) return -1;

    auto devices = enumerateVideoDevices();
    if (deviceIndex < 0 || deviceIndex >= static_cast<KInt>(devices.size())) return -1;

    s->devicePath = devices[deviceIndex];
    if (!isValidDevicePathStr(s->devicePath)) return -1;

    s->width = width;
    s->height = height;
    s->frameSize = static_cast<size_t>(width) * height * 4;
    s->opened.store(true);
    CAM_LOG("Opened %s %dx%d", s->devicePath.c_str(), width, height);
    return 0;
}
KOALA_INTEROP_DIRECT_4(CameraCapture_Open, KInt, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: close()
// ---------------------------------------------------------------------------

void impl_CameraCapture_Close(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    s->cleanup();
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_Close, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: isOpen()
// ---------------------------------------------------------------------------

KBoolean impl_CameraCapture_IsOpen(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->opened.load() : false;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_IsOpen, KBoolean, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: captureStill(output, capacity, stillWidth, stillHeight) - single
// frame via ffmpeg, optionally at a larger size than the preview stream
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_CaptureStill(KNativePointer self, KNativePointer output, KInt capacity, KInt stillWidth, KInt stillHeight) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->opened.load()) return -1;
    if (!isValidDevicePathStr(s->devicePath)) return -1;
    if (stillWidth <= 0 || stillHeight <= 0) return -1;
    const int64_t stillBytes = static_cast<int64_t>(stillWidth) * stillHeight * 4;
    if (stillBytes > static_cast<int64_t>(capacity)) return -1;
    auto* out = reinterpret_cast<uint8_t*>(output);

    // V4L2 devices allow a single consumer: while the preview ffmpeg is
    // streaming, a second open fails with EBUSY, so the still capture must
    // pause it (avfoundation tolerates concurrent opens, but pausing there
    // too is harmless and keeps one code path). Holding s->mutex also
    // serializes against startStream/stopStream/close, which the previous
    // lock-free capture raced.
    std::lock_guard<std::mutex> lock(s->mutex);
    const bool wasStreaming = s->streaming.load();
    if (wasStreaming) s->stopStreamInternal();

    // Ask the device for the still size natively (-video_size); when it
    // rejects the size, retry without it and let the scale filter produce
    // the requested dimensions from the default capture size.
    int bytesRead = execFfmpegToBuffer(s->buildFfmpegCmd(/*singleFrame=*/true, stillWidth, stillHeight).c_str(), out, capacity);
    if (bytesRead < 0) {
        bytesRead = execFfmpegToBuffer(s->buildFfmpegCmd(/*singleFrame=*/true, stillWidth, stillHeight, /*nativeSize=*/false).c_str(), out, capacity);
    }

    if (wasStreaming) {
        // Bring the preview back; best effort — if the respawn fails, the
        // ETS stall watchdog's restart path rebuilds it on the next readFrame.
        if (spawnStreamPipe(s->buildFfmpegCmd(/*singleFrame=*/false), s->streamFd, s->streamPid)) {
            s->resetStreamWatch();
            s->streaming.store(true);
        } else {
            s->streaming.store(false);
            CAM_LOG("CaptureStill: preview respawn failed");
        }
    }

    if (static_cast<int64_t>(bytesRead) < stillBytes) return -1;
    return bytesRead;
}
KOALA_INTEROP_DIRECT_5(CameraCapture_CaptureStill, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: startStream() - streaming via ffmpeg pipe
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_StartStream(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->opened.load()) return -1;
    std::lock_guard<std::mutex> lock(s->mutex);

    if (s->streaming.load()) return -1;
    if (!isValidDevicePathStr(s->devicePath)) return -1;

    std::string cmd = s->buildFfmpegCmd(/*singleFrame=*/false);

    if (!spawnStreamPipe(cmd, s->streamFd, s->streamPid)) {
        CAM_LOG("Failed to start ffmpeg stream for %s", s->devicePath.c_str());
        return -1;
    }
    s->resetStreamWatch();
    s->streaming.store(true);
    CAM_LOG("Streaming from %s", s->devicePath.c_str());
    return 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_StartStream, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: readFrame(output, capacity) - read one frame from streaming pipe
// ---------------------------------------------------------------------------

// Reads one complete frame, never blocking the caller for more than a bounded
// wait. Returns the frame size on success, 0 when no complete frame arrived in
// time (undelivered pipe bytes are preserved — only latency is added), and a
// negative value when the stream is dead: ffmpeg exited, the pipe errored, a
// frame is stuck mid-delivery, or the content froze (see FROZEN_FRAME_LIMIT).
// The negative value is the ETS layer's cue to restart the ffmpeg pipe.
KInt impl_CameraCapture_ReadFrame(KNativePointer self, KNativePointer output, KInt capacity) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || s->streamFd < 0 || !s->streaming.load() || !output || capacity <= 0) return -1;

    auto* out = reinterpret_cast<uint8_t*>(output);
    const size_t toRead = std::min(static_cast<size_t>(capacity), s->frameSize);
    const int fd = s->streamFd;

    // Wait longer once a partial frame is in flight: those bytes cannot go
    // back into the pipe, so the frame must be completed from here on.
    const int64_t deadline = nowMs() + (s->frameCarry.empty() ? READ_WAIT_MS : READ_CARRY_WAIT_MS);
    while (s->frameCarry.size() < toRead) {
        const int64_t remain = deadline - nowMs();
        if (remain <= 0) {
            // Timed out. A carry stuck open for seconds means the pipe wedged
            // mid-frame; restart rather than carry a torn prefix forever.
            if (!s->frameCarry.empty() && nowMs() - s->carrySinceMs > CARRY_STUCK_MS) {
                s->resetStreamWatch();
                return -2;
            }
            return 0;
        }
        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        const int pr = poll(&pfd, 1, static_cast<int>(remain));
        if (pr < 0) {
            if (errno == EINTR) continue;
            return -2;
        }
        if (pr == 0) continue; // re-check the deadline on the next spin
        if (pfd.revents & (POLLHUP | POLLERR | POLLNVAL)) return -2;
        uint8_t chunk[65536];
        const size_t want = std::min(sizeof(chunk), toRead - s->frameCarry.size());
        const ssize_t n = read(fd, chunk, want);
        if (n < 0) {
            if (errno == EINTR || errno == EAGAIN) continue;
            return -2;
        }
        if (n == 0) return -2; // EOF: the writer end is gone
        if (s->frameCarry.empty()) s->carrySinceMs = nowMs();
        s->frameCarry.insert(s->frameCarry.end(), chunk, chunk + n);
    }

    // The fill loop above caps reads at exactly one frame, so the carry is one
    // partial-or-complete frame and nothing beyond it: consume it whole.
    memcpy(out, s->frameCarry.data(), toRead);
    s->frameCarry.clear();

    // Frozen-content watchdog (see FROZEN_FRAME_LIMIT): bit-identical samples
    // across consecutive delivered frames mean the camera stopped and the
    // pipe is re-serving one frame. Report dead so the stream is reopened.
    uint8_t sample[FROZEN_SAMPLE_BYTES];
    s->sampleFrame(out, toRead, sample);
    if (s->hasLastSample && memcmp(s->lastSample, sample, sizeof(sample)) == 0) {
        if (++s->frozenFrames >= FROZEN_FRAME_LIMIT) {
            CAM_LOG("ReadFrame: frame content frozen %zu frames; reporting stream dead", s->frozenFrames);
            s->resetStreamWatch();
            return -2;
        }
    } else {
        s->frozenFrames = 0;
    }
    memcpy(s->lastSample, sample, sizeof(sample));
    s->hasLastSample = true;
    return static_cast<KInt>(toRead);
}
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadFrame, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: stopStream()
// ---------------------------------------------------------------------------

void impl_CameraCapture_StopStream(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    s->stopStreamInternal();
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_StopStream, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: setMirrorFilter(mirrored) - toggle hflip, restarting stream if active
// ---------------------------------------------------------------------------

void impl_CameraCapture_SetMirrorFilter(KNativePointer self, KBoolean mirrored) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    bool wasStreaming = s->streaming.load();
    if (wasStreaming) {
        s->stopStreamInternal();
    }
    s->mirrorFilter = mirrored;
    if (wasStreaming) {
        if (!isValidDevicePathStr(s->devicePath)) return;
        std::string cmd = s->buildFfmpegCmd(/*singleFrame=*/false);
        if (!spawnStreamPipe(cmd, s->streamFd, s->streamPid)) {
            CAM_LOG("Failed to restart ffmpeg stream after mirror toggle");
            return;
        }
        s->resetStreamWatch();
        s->streaming.store(true);
        CAM_LOG("Stream restarted (mirror=%d)", s->mirrorFilter);
    }
}
KOALA_INTEROP_DIRECT_V2(CameraCapture_SetMirrorFilter, KNativePointer, KBoolean)

// ---------------------------------------------------------------------------
// Interop: hasFrame() - check if streaming pipe has data
// ---------------------------------------------------------------------------

KVMObjectHandle impl_CameraCapture_HasFrame(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->streaming.load()) return nullptr;
    KVMObjectHandle result = nullptr;
    KVMDeferred* deferred = CreateDeferred(vmContext, &result);
    deferred->resolve(deferred, nullptr, 0);
    return result;
}
KOALA_INTEROP_CTX_1(CameraCapture_HasFrame, KVMObjectHandle, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: unblockHasFrame()
// ---------------------------------------------------------------------------

void impl_CameraCapture_UnblockHasFrame(KNativePointer self) {
    // No-op on Linux (hasFrame resolves immediately)
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_UnblockHasFrame, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getWidth(), getHeight()
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetWidth(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->width : 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetWidth, KInt, KNativePointer)

KInt impl_CameraCapture_GetHeight(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->height : 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetHeight, KInt, KNativePointer)

// Still size is always exactly the requested one (the ffmpeg scale filter
// outputs the requested dimensions or the capture fails), so there is no
// "actual" size to report.
KInt impl_CameraCapture_GetLastStillWidth(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetLastStillWidth, KInt, KNativePointer)

KInt impl_CameraCapture_GetLastStillHeight(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetLastStillHeight, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: isValidDevicePath()
// ---------------------------------------------------------------------------

KBoolean impl_CameraCapture_IsValidDevicePath(const KStringPtr& path) {
    if (!path.c_str()) return false;
    return isValidDevicePathStr(std::string(path.c_str()));
}
KOALA_INTEROP_1(CameraCapture_IsValidDevicePath, KBoolean, KStringPtr)

// Linux: no YUV access (FFmpeg outputs RGBA directly)
KInt impl_CameraCapture_ReadYPlane(KNativePointer, KNativePointer, KInt) { return 0; }
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadYPlane, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_CameraCapture_GetYStride(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetYStride, KInt, KNativePointer)

KBoolean impl_CameraCapture_HasYuv(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(CameraCapture_HasYuv, KBoolean, KNativePointer)

#elif defined(KOALA_OHOS) // OHOS Camera NDK implementation

#include <ohcamera/camera.h>
#include <ohcamera/camera_manager.h>
#include <ohcamera/camera_input.h>
#include <ohcamera/capture_session.h>
#include <ohcamera/preview_output.h>
#include <ohcamera/camera_device.h>
#include <ohcamera/photo_output.h>
#include <ohcamera/photo_native.h>
#include <multimedia/image_framework/image/image_native.h>
#include <multimedia/image_framework/image/image_receiver_native.h>
#include <multimedia/image_framework/image/image_common.h>
#include <multimedia/image_framework/image/image_source_native.h>
#include <multimedia/image_framework/image/pixelmap_native.h>
#include <native_buffer/native_buffer.h>
#include <native_window/external_window.h>
#include <hilog/log.h>

#include <cstdio>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "CameraNative"
#define CAM_LOG(fmt, ...) OH_LOG_INFO(LOG_APP, fmt, ##__VA_ARGS__)
#define CAM_ERR(fmt, ...) OH_LOG_ERROR(LOG_APP, fmt, ##__VA_ARGS__)

// The OHOS camera service can stop delivering frames with no client-visible
// error (app frozen by the resource scheduler, competing client, service-side
// session teardown) and no status callback is registered to learn about it.
// When streaming but no complete frame arrived for this long, ReadFrame
// reports the stream dead (negative) so the ETS layer reopens the capture —
// the same contract as the Linux ffmpeg path.
static constexpr int64_t STALLED_STREAM_MS = 2000;

static int64_t ohosNowMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

struct CameraCaptureState;

// Global active state for the image receiver callback.
// OH_ImageReceiverNative_On callback has no user-data parameter, so we use an atomic pointer.
// cleanup() stores nullptr before releasing resources; the callback checks before dereferencing.
std::atomic<CameraCaptureState*> g_activeCameraState{nullptr};

static void onPhotoAvailable(Camera_PhotoOutput* photoOutput, OH_PhotoNative* photo);

// Routing for the still-capture PhotoAvailable callback (also no user data).
// Armed for the lifetime of the still photo output and cut by
// detachStillOutput() before that output is released. Not a plain global
// handoff: the callback takes g_stillHandoffMutex, checks the identity
// (routing state AND stillPhotoOutput), and increments stillCallbackRefs
// before dropping the lock, so teardown can drain in-flight callbacks —
// OH_PhotoOutput_UnregisterPhotoAvailableCallback does NOT wait for them.
std::atomic<CameraCaptureState*> g_stillCameraState{nullptr};
static std::mutex g_stillHandoffMutex;

static void detachStillOutput(CameraCaptureState* s);

struct CameraCaptureState {
    Camera_Manager* manager{nullptr};
    Camera_Input* cameraInput{nullptr};
    Camera_CaptureSession* captureSession{nullptr};
    Camera_PreviewOutput* previewOutput{nullptr};
    OH_ImageReceiverNative* imageReceiver{nullptr};
    OH_ImageReceiverOptions* imageReceiverOptions{nullptr};
    OHNativeWindow* nativeWindow{nullptr};

    Camera_Device* cameras{nullptr};
    uint32_t cameraCount{0};
    Camera_OutputCapability* outputCapability{nullptr};
    Camera_Profile selectedProfile{CAMERA_FORMAT_YUV_420_SP, {0, 0}};

    int width{0};
    int height{0};
    size_t frameSize{0};
    std::atomic<bool> opened{false};
    std::atomic<bool> streaming{false};
    std::atomic<bool> mirrorFilter{false};
    int sensorOrientation{0}; // degrees CW to rotate for correct display
    std::atomic<int> frameCount{0};
    // Frames dropped by the callback (ring full or size mismatch) — a burst
    // here means the consumer fell behind; before the atomic-write fix such
    // overflows wrote partial frames and corrupted every later frame.
    std::atomic<int> droppedFrames{0};
    // Monotonic ms of the last frame written to the ring; seeded at
    // StartStream so a session that dies before the first frame is caught
    // too. ReadFrame's stall watchdog compares against it (STALLED_STREAM_MS).
    std::atomic<int64_t> lastFrameMs{0};

    std::unique_ptr<FrameRingBuffer> ring;
    std::vector<uint8_t> rgbaBuffer;

    // High-res still capture. A photo output (photoProfiles are the sensor's
    // large JPEG sizes) is created once, attached to the running session on
    // the first captureStill(), and left attached: the camera service allows
    // a single session per device, so re-adding it per capture would
    // renegotiate streams and interrupt the preview on every shutter. The
    // JPEG is delivered to onPhotoAvailable and decoded straight into the
    // caller's buffer — no still ring needed. Released by detachStillOutput()
    // (attach failure or cleanup); stillPhotoAttached tracks whether it is
    // part of the current session config.
    Camera_PhotoOutput* stillPhotoOutput{nullptr};
    bool stillPhotoAttached{false};
    std::vector<uint8_t> stillJpeg;
    std::atomic<bool> stillJpegReady{false};
    std::atomic<bool> stillInProgress{false};
    // onPhotoAvailable callbacks currently running (see g_stillCameraState):
    // detachStillOutput() waits for this to drain before unregistering and
    // releasing the photo output, so a callback can never touch freed state.
    std::atomic<int> stillCallbackRefs{0};

    std::atomic<KVMDeferred*> hasFrameDeferred{nullptr};
    std::mutex mutex;

    std::mutex captureMutex;
    std::condition_variable captureCond;
    std::atomic<bool> frameReady{false};

    struct DeviceInfo {
        std::string id;
        std::string name;
        int position;
    };
    static std::vector<DeviceInfo> cachedDevices;
    static std::mutex cachedDevicesMutex;

    void cleanup() {
        CAM_LOG("cleanup: start");
        opened.store(false);
        streaming.store(false);
        frameReady.store(false);
        // Wake condvar waiters right away: their predicates all include
        // "!opened", so they must not sleep out their timeout while teardown
        // holds s->mutex (they relock it after waking).
        captureCond.notify_all();

        // Unregister callback FIRST to prevent new callbacks from firing.
        // This must happen before releasing the image receiver or stopping the session.
        if (nativeWindow) {
            OH_NativeWindow_DestroyNativeWindow(nativeWindow);
            nativeWindow = nullptr;
        }
        if (imageReceiver) {
            OH_ImageReceiverNative_Off(imageReceiver);
        }

        // Null out global pointer so any in-flight callback bails
        g_activeCameraState.store(nullptr, std::memory_order_release);

        // Tear down the still capture: detach the photo output from the
        // session config first (mirroring the attach), then release it via
        // detachStillOutput(), which cuts callback routing and drains
        // in-flight onPhotoAvailable callbacks BEFORE unregister/release —
        // a racing close() during a capture is exactly the case where a
        // callback could otherwise touch the state after free.
        if (captureSession && stillPhotoAttached && stillPhotoOutput) {
            OH_CaptureSession_Stop(captureSession);
            OH_CaptureSession_BeginConfig(captureSession);
            OH_CaptureSession_RemovePhotoOutput(captureSession, stillPhotoOutput);
            OH_CaptureSession_CommitConfig(captureSession);
            stillPhotoAttached = false;
        }
        detachStillOutput(this);

        auto* d = hasFrameDeferred.exchange(nullptr);
        if (d) d->resolve(d, nullptr, 0);
        captureCond.notify_all();

        if (captureSession) {
            CAM_LOG("cleanup: stopping session");
            OH_CaptureSession_Stop(captureSession);
            OH_CaptureSession_Release(captureSession);
            captureSession = nullptr;
        }
        if (previewOutput) {
            OH_PreviewOutput_Release(previewOutput);
            previewOutput = nullptr;
        }
        if (imageReceiver) {
            OH_ImageReceiverNative_Release(imageReceiver);
            imageReceiver = nullptr;
        }
        if (imageReceiverOptions) {
            OH_ImageReceiverOptions_Release(imageReceiverOptions);
            imageReceiverOptions = nullptr;
        }
        if (cameraInput) {
            OH_CameraInput_Close(cameraInput);
            OH_CameraInput_Release(cameraInput);
            cameraInput = nullptr;
        }
        if (outputCapability) {
            OH_CameraManager_DeleteSupportedCameraOutputCapability(manager, outputCapability);
            outputCapability = nullptr;
        }
        if (cameras) {
            OH_CameraManager_DeleteSupportedCameras(manager, cameras, cameraCount);
            cameras = nullptr;
            cameraCount = 0;
        }
        if (manager) {
            OH_Camera_DeleteCameraManager(manager);
            manager = nullptr;
        }
        // No frameMutex needed here: OH_ImageReceiverNative_Off (called above)
        // unregisters the callback before we reach this point, so no in-flight
        // callback can write to the ring concurrently (unlike the Android path).
        if (ring) ring->reset();
        CAM_LOG("cleanup: done");
    }

    ~CameraCaptureState() {
        CAM_LOG("~CameraCaptureState: this=%p opened=%d streaming=%d",
            (void*)this, opened.load(), streaming.load());
        cleanup();
        CAM_LOG("~CameraCaptureState: done");
    }
};

std::vector<CameraCaptureState::DeviceInfo> CameraCaptureState::cachedDevices;
std::mutex CameraCaptureState::cachedDevicesMutex;

static void onImageReceiverCallback(OH_ImageReceiverNative* receiver) {
    auto* s = g_activeCameraState.load(std::memory_order_acquire);
    if (!s) return;
    // Re-check streaming under atomic to close the race window with cleanup().
    // cleanup() sets streaming=false before calling OH_ImageReceiverNative_Off/Release,
    // so if we see streaming=true here, the receiver is still valid.
    if (!s->streaming.load(std::memory_order_acquire)) return;

    OH_ImageNative* image = nullptr;
    Image_ErrorCode irc = OH_ImageReceiverNative_ReadLatestImage(receiver, &image);
    if (irc != IMAGE_SUCCESS || !image) {
        CAM_LOG("onFrame: ReadLatestImage failed: %d", (int)irc);
        return;
    }

    Image_Size imgSize{0, 0};
    OH_ImageNative_GetImageSize(image, &imgSize);

    // GetComponentTypes may crash on some OHOS versions if image internals are NULL.
    // Use known component type for the preview format instead.
    const uint32_t componentType = 4; // IMAGE_COMPONENT_FORMAT_RAW
    OH_NativeBuffer* nativeBuffer = nullptr;
    OH_ImageNative_GetByteBuffer(image, componentType, &nativeBuffer);

    // RAII guard: ensure image is always released, even if conversion code throws
    // or an early return is taken.
    struct ImageReleaser {
        OH_ImageNative* img;
        ~ImageReleaser() { if (img) OH_ImageNative_Release(img); }
    } releaser{image};

    int fc = s->frameCount.fetch_add(1) + 1;

    // Bail if cleanup ran while we were reading the image
    if (!s->streaming.load(std::memory_order_acquire)) {
        return;
    }

    if (nativeBuffer) {
        size_t bufSize = 0;
        OH_ImageNative_GetBufferSize(image, componentType, &bufSize);

        void* data = nullptr;
        OH_NativeBuffer_Map(nativeBuffer, &data);

        if (data && bufSize > 0 && s->ring) {
            size_t rgbaSize = static_cast<size_t>(s->width) * s->height * 4;
            bool frameWritten = false;
            if (s->selectedProfile.format == CAMERA_FORMAT_RGBA_8888) {
                // Frame-atomic write: appending a partial frame permanently
                // misaligns the ring's RGBA byte stream — the misread pixels
                // latch onto the 0xFF alpha bytes and the preview turns blue
                // and torn (same bug class !983 fixed on Android). Drop the
                // frame when it cannot fit whole.
                if (bufSize >= rgbaSize && s->ring->freeSpace() >= rgbaSize) {
                    s->ring->write(static_cast<uint8_t*>(data), rgbaSize);
                    frameWritten = true;
                }
            } else {
                // YUV_420_SP (NV21) → RGBA conversion with sensor-orientation-aware rotation
                int srcW = static_cast<int>(imgSize.width);
                int srcH = static_cast<int>(imgSize.height);
                if (srcW <= 0) srcW = static_cast<int>(s->selectedProfile.size.width);
                if (srcH <= 0) srcH = static_cast<int>(s->selectedProfile.size.height);

                auto* yuvData = static_cast<uint8_t*>(data);

                int32_t rowStride = 0;
                OH_ImageNative_GetRowStride(image, componentType, &rowStride);
                if (rowStride <= 0) rowStride = srcW;

                // Convert only when the whole frame can be produced and
                // stored atomically; drop it otherwise. All three checks:
                // - delivered pixel count matches the profile dims the ring
                //   and frameSize are built on (else the rotation loops would
                //   overflow rgbaBuffer on a HAL size mismatch);
                // - the mapped buffer covers the Y and UV planes the
                //   conversion reads (rowStride * srcH * 1.5 bytes);
                // - the ring has room for a whole frame — freeSpace can only
                //   grow during the conversion (single producer), so the
                //   write below is guaranteed complete. A partial write would
                //   permanently misalign the ring's RGBA byte stream.
                size_t yuvSize = static_cast<size_t>(rowStride) * srcH * 3 / 2;
                if (static_cast<size_t>(srcW) * srcH * 4 == rgbaSize &&
                    bufSize >= yuvSize &&
                    s->ring->freeSpace() >= rgbaSize) {
                    if (s->rgbaBuffer.size() < rgbaSize)
                        s->rgbaBuffer.resize(rgbaSize);
                    auto& rgba = s->rgbaBuffer;
                    auto* rgba32 = reinterpret_cast<uint32_t*>(rgba.data());

                    // Lambda: convert a YUV source pixel (sx, sy) to RGBA32
                    auto yuvToPixel = [&](int32_t sx, int32_t sy) -> uint32_t {
                        int32_t yIdx = sy * rowStride + sx;
                        int32_t uvRow = sy / 2;
                        int32_t uvCol = sx / 2;
                        int32_t uvIdx = rowStride * srcH + uvRow * rowStride + uvCol * 2;
                        int Y = yuvData[yIdx];
                        int V = yuvData[uvIdx] - 128;
                        int U = yuvData[uvIdx + 1] - 128;
                        int R = Y + ((V * 1436) >> 10);
                        int G = Y - ((U * 352 + V * 731) >> 10);
                        int B = Y + ((U * 1815) >> 10);
                        uint8_t r = static_cast<uint8_t>(R < 0 ? 0 : (R > 255 ? 255 : R));
                        uint8_t g = static_cast<uint8_t>(G < 0 ? 0 : (G > 255 ? 255 : G));
                        uint8_t b = static_cast<uint8_t>(B < 0 ? 0 : (B > 255 ? 255 : B));
                        return (uint32_t)r | ((uint32_t)g << 8) | ((uint32_t)b << 16) | (0xFFu << 24);
                    };

                    int rotation = s->sensorOrientation;
                    rotation = ((rotation % 360) + 360) % 360;
                    rotation = (rotation / 90) * 90;  // 0, 90, 180, or 270

                    bool flip = s->mirrorFilter.load();

                    if (rotation == 90) {
                        int outW = srcH, outH = srcW;
                        if (flip) {
                            for (int oy = 0; oy < outH; oy++) {
                                int32_t ix = oy;
                                size_t rowOff = oy * outW;
                                for (int ox = 0; ox < outW; ox++) {
                                    rgba32[rowOff + (outW - 1 - ox)] = yuvToPixel(ix, srcH - 1 - ox);
                                }
                            }
                        } else {
                            for (int oy = 0; oy < outH; oy++) {
                                int32_t ix = oy;
                                size_t rowOff = oy * outW;
                                for (int ox = 0; ox < outW; ox++) {
                                    rgba32[rowOff + ox] = yuvToPixel(ix, srcH - 1 - ox);
                                }
                            }
                        }
                    } else if (rotation == 180) {
                        if (flip) {
                            for (int row = 0; row < srcH; row++) {
                                size_t rowOff = row * srcW;
                                for (int col = 0; col < srcW; col++) {
                                    rgba32[rowOff + (srcW - 1 - col)] = yuvToPixel(srcW - 1 - col, srcH - 1 - row);
                                }
                            }
                        } else {
                            for (int row = 0; row < srcH; row++) {
                                size_t rowOff = row * srcW;
                                for (int col = 0; col < srcW; col++) {
                                    rgba32[rowOff + col] = yuvToPixel(srcW - 1 - col, srcH - 1 - row);
                                }
                            }
                        }
                    } else if (rotation == 270) {
                        int outW = srcH, outH = srcW;
                        if (flip) {
                            for (int oy = 0; oy < outH; oy++) {
                                int32_t ix = srcW - 1 - oy;
                                size_t rowOff = oy * outW;
                                for (int ox = 0; ox < outW; ox++) {
                                    rgba32[rowOff + (outW - 1 - ox)] = yuvToPixel(ix, ox);
                                }
                            }
                        } else {
                            for (int oy = 0; oy < outH; oy++) {
                                int32_t ix = srcW - 1 - oy;
                                size_t rowOff = oy * outW;
                                for (int ox = 0; ox < outW; ox++) {
                                    rgba32[rowOff + ox] = yuvToPixel(ix, ox);
                                }
                            }
                        }
                    } else {
                        // 0° — no rotation
                        if (flip) {
                            for (int row = 0; row < srcH; row++) {
                                size_t rowOff = row * srcW;
                                for (int col = 0; col < srcW; col++) {
                                    rgba32[rowOff + (srcW - 1 - col)] = yuvToPixel(col, row);
                                }
                            }
                        } else {
                            for (int row = 0; row < srcH; row++) {
                                size_t rowOff = row * srcW;
                                for (int col = 0; col < srcW; col++) {
                                    rgba32[rowOff + col] = yuvToPixel(col, row);
                                }
                            }
                        }
                    }
                    s->ring->write(rgba.data(), rgbaSize);
                    frameWritten = true;
                }
            }

            if (!frameWritten) {
                int drops = s->droppedFrames.fetch_add(1) + 1;
                if (drops % 300 == 1) {
                    CAM_LOG("onFrame #%d: dropped frame %d (format=%d bufSize=%zu rgbaSize=%zu)",
                            fc, drops, (int)s->selectedProfile.format, bufSize, rgbaSize);
                }
            } else if (fc % 300 == 1) {
                CAM_LOG("onFrame #%d: wrote to ring buffer", fc);
            }

            if (frameWritten) {
                s->lastFrameMs.store(ohosNowMs());
                auto* d = s->hasFrameDeferred.exchange(nullptr);
                if (d) d->resolve(d, nullptr, 0);
                s->frameReady.store(true);
                s->captureCond.notify_all();
            }
        }

        OH_NativeBuffer_Unmap(nativeBuffer);
    }
}

// PhotoAvailable fires on a camera-service thread with the encoded JPEG.
// Copy the bytes out and wake the captureStill() waiter; decode happens on the
// caller's thread. stillJpeg is a plain vector shared with captureStill(), so
// the one-shot check and the copy run under captureMutex (captureStill waits
// on that condvar without holding s->mutex, never captureMutex).
static void onPhotoAvailable(Camera_PhotoOutput* photoOutput, OH_PhotoNative* photo) {
    if (!photo) return;
    // Pin the state for the callback's duration: take the routing under the
    // handoff mutex, check both identities (state AND photo output — a stale
    // delivery from before teardown must not reach a reused state), and bump
    // stillCallbackRefs before releasing the mutex. detachStillOutput() then
    // guarantees the state outlives this callback (unregister alone does not
    // wait for in-flight callbacks).
    CameraCaptureState* s = nullptr;
    {
        std::lock_guard<std::mutex> lock(g_stillHandoffMutex);
        s = g_stillCameraState.load(std::memory_order_acquire);
        if (!s) return;
        if (s->stillPhotoOutput != photoOutput) return;
        s->stillCallbackRefs.fetch_add(1, std::memory_order_acq_rel);
    }
    struct StillCallbackPin {
        CameraCaptureState* state;
        ~StillCallbackPin() {
            state->stillCallbackRefs.fetch_sub(1, std::memory_order_acq_rel);
            // Lock before notifying so a drainer in its predicate check
            // cannot miss the decrement.
            std::lock_guard<std::mutex> lock(state->captureMutex);
            state->captureCond.notify_all();
        }
    } callbackPin{s};

    // The photo is a camera-service loan — release it on every exit path.
    struct PhotoReleaser {
        OH_PhotoNative* photo;
        ~PhotoReleaser() { OH_PhotoNative_Release(photo); }
    } photoReleaser{photo};

    // GetMainImage hands out a non-owning OH_ImageNative wrapper around the
    // photo's shared image. Only OH_PhotoNative_Release (photoReleaser) frees
    // the shared image; calling OH_ImageNative_Release here would release
    // storage the photo still owns — a double free. The small wrapper struct
    // leaks per capture, matching the OHOS camera unit-test pattern.
    OH_ImageNative* image = nullptr;
    if (OH_PhotoNative_GetMainImage(photo, &image) != CAMERA_OK || !image) return;

    const uint32_t componentType = 4; // IMAGE_COMPONENT_FORMAT_RAW (encoded bytes)
    OH_NativeBuffer* nativeBuffer = nullptr;
    OH_ImageNative_GetByteBuffer(image, componentType, &nativeBuffer);
    if (nativeBuffer) {
        size_t bufSize = 0;
        OH_ImageNative_GetBufferSize(image, componentType, &bufSize);
        void* data = nullptr;
        OH_NativeBuffer_Map(nativeBuffer, &data);
        if (data && bufSize > 0) {
            bool delivered = false;
            {
                std::lock_guard<std::mutex> lock(s->captureMutex);
                // One shot per capture; a duplicate delivery must not clobber
                // the frame the waiter is about to read.
                if (!s->stillJpegReady.load(std::memory_order_acquire)) {
                    s->stillJpeg.assign(static_cast<uint8_t*>(data), static_cast<uint8_t*>(data) + bufSize);
                    s->stillJpegReady.store(true, std::memory_order_release);
                    delivered = true;
                }
            }
            if (delivered) s->captureCond.notify_all();
        }
        OH_NativeBuffer_Unmap(nativeBuffer);
    }
}

// Disarm still-callback routing if it still points at s. No drain: callers
// keep the state alive; full teardown is detachStillOutput().
static void unrouteStillCallbacks(CameraCaptureState* s) {
    std::lock_guard<std::mutex> lock(g_stillHandoffMutex);
    if (g_stillCameraState.load() == s) g_stillCameraState.store(nullptr, std::memory_order_release);
}

// Cut still-callback routing and release the photo output. Callers: cleanup()
// and the attach-failure path in captureStill(). The drain is the fix for the
// unregister/teardown race: it waits for pinned onPhotoAvailable callbacks to
// leave the state before the photo output is unregistered and released.
static void detachStillOutput(CameraCaptureState* s) {
    unrouteStillCallbacks(s);
    {
        std::unique_lock<std::mutex> lock(s->captureMutex);
        s->captureCond.wait(lock, [s]() { return s->stillCallbackRefs.load() == 0; });
    }
    if (s->stillPhotoOutput) {
        OH_PhotoOutput_UnregisterPhotoAvailableCallback(s->stillPhotoOutput, &onPhotoAvailable);
        OH_PhotoOutput_Release(s->stillPhotoOutput);
        s->stillPhotoOutput = nullptr;
    }
}

// Largest photo size per enumeration index (see queryMaxPhotoSize below).
// Cached because the ETS facade asks width and height as two separate calls
// and an uncached query creates and destroys a whole CameraManager per call.
// Mutable globals justified: keyed by device index and shared by all capture
// instances, not instance state; entries live until refreshDeviceList()
// reports a changed device set (which clears the cache below); guarded by
// cachedMaxPhotoSizeMutex.
static std::mutex cachedMaxPhotoSizeMutex;
static std::unordered_map<int, std::pair<uint32_t, uint32_t>> cachedMaxPhotoSize;

static void refreshDeviceList() {
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    CameraCaptureState::cachedDevices.clear();
    {
        std::lock_guard<std::mutex> maxSizeLock(cachedMaxPhotoSizeMutex);
        cachedMaxPhotoSize.clear();
    }

    CAM_LOG("refreshDeviceList: starting");
    Camera_Manager* mgr = nullptr;
    if (OH_Camera_GetCameraManager(&mgr) != CAMERA_OK || !mgr) {
        CAM_ERR("refreshDeviceList: failed to get CameraManager");
        return;
    }

    Camera_Device* cams = nullptr;
    uint32_t size = 0;
    if (OH_CameraManager_GetSupportedCameras(mgr, &cams, &size) != CAMERA_OK || !cams) {
        CAM_ERR("refreshDeviceList: failed to get supported cameras");
        OH_Camera_DeleteCameraManager(mgr);
        return;
    }
    CAM_LOG("refreshDeviceList: found %u cameras", size);

    for (uint32_t i = 0; i < size; i++) {
        CameraCaptureState::DeviceInfo info;
        info.id = cams[i].cameraId ? std::string(cams[i].cameraId) : std::to_string(i);
        info.name = "Camera " + std::to_string(i);
        info.position = 0;
        if (cams[i].cameraPosition == CAMERA_POSITION_FRONT) info.position = 1;
        else if (cams[i].cameraPosition == CAMERA_POSITION_BACK) info.position = 2;
        CameraCaptureState::cachedDevices.push_back(info);
    }

    OH_CameraManager_DeleteSupportedCameras(mgr, cams, size);
    OH_Camera_DeleteCameraManager(mgr);
}

static Camera_Profile findBestPreviewProfile(Camera_OutputCapability* cap, int targetW, int targetH) {
    Camera_Profile best{CAMERA_FORMAT_YUV_420_SP, {static_cast<uint32_t>(targetW), static_cast<uint32_t>(targetH)}};
    if (!cap || cap->previewProfilesSize == 0) return best;

    // Prefer RGBA_8888 if available, fall back to YUV_420_SP
    Camera_Profile* rgbaProfile = nullptr;
    Camera_Profile* yuvProfile = nullptr;
    Camera_Profile* closestProfile = nullptr;
    int closestDiff = INT32_MAX;

    for (uint32_t i = 0; i < cap->previewProfilesSize; i++) {
        auto* p = cap->previewProfiles[i];
        if (!p) continue;
        if (p->format == CAMERA_FORMAT_RGBA_8888 && !rgbaProfile) rgbaProfile = p;
        if (p->format == CAMERA_FORMAT_YUV_420_SP && !yuvProfile) yuvProfile = p;
        int diff = abs((int)p->size.width - targetW) + abs((int)p->size.height - targetH);
        if (diff < closestDiff) {
            closestDiff = diff;
            closestProfile = p;
        }
    }

    auto* chosen = rgbaProfile ? rgbaProfile : (yuvProfile ? yuvProfile : closestProfile);
    if (chosen) best = *chosen;
    return best;
}

// Pick the photo profile closest to the requested still size. Photo profiles
// are the sensor's large JPEG capture sizes — the still-capture equivalent of
// Android's full-res still ImageReader. Returns a zero size when the device
// has none (caller falls back to a preview-res frame).
static Camera_Profile findBestPhotoProfile(Camera_OutputCapability* cap, int targetW, int targetH) {
    Camera_Profile best{CAMERA_FORMAT_JPEG, {0, 0}};
    if (!cap || cap->photoProfilesSize == 0) return best;
    const int64_t targetPixels = static_cast<int64_t>(targetW) * targetH;
    int64_t bestDiff = INT64_MAX;
    for (uint32_t i = 0; i < cap->photoProfilesSize; i++) {
        auto* p = cap->photoProfiles[i];
        if (!p) continue;
        const int64_t pixels = static_cast<int64_t>(p->size.width) * p->size.height;
        const int64_t diff = pixels > targetPixels ? pixels - targetPixels : targetPixels - pixels;
        if (diff < bestDiff) {
            bestDiff = diff;
            best = *p;
        }
    }
    return best;
}

// Largest photo size for a device, in native sensor orientation (the ETS
// facade swaps for display on 90/270° sensors, same convention as open()).
// Served from the cache above after the first query; only successful (non-
// zero) results are cached, so a transiently failing query is retried.
static void queryMaxPhotoSize(int deviceIndex, uint32_t* maxWidth, uint32_t* maxHeight) {
    {
        std::lock_guard<std::mutex> lock(cachedMaxPhotoSizeMutex);
        auto cached = cachedMaxPhotoSize.find(deviceIndex);
        if (cached != cachedMaxPhotoSize.end()) {
            *maxWidth = cached->second.first;
            *maxHeight = cached->second.second;
            return;
        }
    }
    *maxWidth = 0;
    *maxHeight = 0;
    Camera_Manager* manager = nullptr;
    if (OH_Camera_GetCameraManager(&manager) != CAMERA_OK || !manager) return;
    Camera_Device* cameras = nullptr;
    uint32_t size = 0;
    if (OH_CameraManager_GetSupportedCameras(manager, &cameras, &size) == CAMERA_OK && cameras &&
        deviceIndex >= 0 && static_cast<uint32_t>(deviceIndex) < size) {
        Camera_OutputCapability* capability = nullptr;
        if (OH_CameraManager_GetSupportedCameraOutputCapability(manager, &cameras[deviceIndex], &capability) == CAMERA_OK && capability) {
            int64_t bestPixels = 0;
            for (uint32_t i = 0; i < capability->photoProfilesSize; i++) {
                auto* p = capability->photoProfiles[i];
                if (!p) continue;
                const int64_t pixels = static_cast<int64_t>(p->size.width) * p->size.height;
                if (pixels > bestPixels) {
                    bestPixels = pixels;
                    *maxWidth = p->size.width;
                    *maxHeight = p->size.height;
                }
            }
            OH_CameraManager_DeleteSupportedCameraOutputCapability(manager, capability);
        }
    }
    if (cameras) OH_CameraManager_DeleteSupportedCameras(manager, cameras, size);
    OH_Camera_DeleteCameraManager(manager);
    if (*maxWidth > 0 && *maxHeight > 0) {
        std::lock_guard<std::mutex> lock(cachedMaxPhotoSizeMutex);
        cachedMaxPhotoSize[deviceIndex] = { *maxWidth, *maxHeight };
    }
}

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------

static void deleteCapture(CameraCaptureState* s) {
    CAM_LOG("deleteCapture: s=%p g_active=%p", (void*)s, (void*)g_activeCameraState.load());
    if (s) delete s;
    CAM_LOG("deleteCapture: done");
}
KNativePointer impl_CameraCapture_GetFinalizer() {
    return fnPtr<CameraCaptureState>(&deleteCapture);
}
KOALA_INTEROP_DIRECT_0(CameraCapture_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------

KNativePointer impl_CameraCapture_Create() {
    return reinterpret_cast<KNativePointer>(new CameraCaptureState());
}
KOALA_INTEROP_DIRECT_0(CameraCapture_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getDeviceCount()
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetDeviceCount() {
    {
        std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
        if (!CameraCaptureState::cachedDevices.empty())
            return static_cast<KInt>(CameraCaptureState::cachedDevices.size());
    }
    refreshDeviceList();
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    return static_cast<KInt>(CameraCaptureState::cachedDevices.size());
}
KOALA_INTEROP_DIRECT_0(CameraCapture_GetDeviceCount, KInt)

// ---------------------------------------------------------------------------
// Interop: getDeviceName(index)
// ---------------------------------------------------------------------------

KStringPtr impl_CameraCapture_GetDeviceName(KInt index) {
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    if (index < 0 || index >= static_cast<KInt>(CameraCaptureState::cachedDevices.size()))
        return KStringPtr("");
    return KStringPtr(CameraCaptureState::cachedDevices[index].name.c_str());
}
KOALA_INTEROP_1(CameraCapture_GetDeviceName, KStringPtr, KInt)

// ---------------------------------------------------------------------------
// Interop: getDevicePosition(index)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetDevicePosition(KInt index) {
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    if (index < 0 || index >= static_cast<KInt>(CameraCaptureState::cachedDevices.size()))
        return 0;
    return CameraCaptureState::cachedDevices[index].position;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetDevicePosition, KInt, KInt)
KInt impl_CameraCapture_GetMaxWidth(KInt index) {
    uint32_t maxWidth = 0;
    uint32_t maxHeight = 0;
    queryMaxPhotoSize(index, &maxWidth, &maxHeight);
    return static_cast<KInt>(maxWidth);
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxWidth, KInt, KInt)

KInt impl_CameraCapture_GetMaxHeight(KInt index) {
    uint32_t maxWidth = 0;
    uint32_t maxHeight = 0;
    queryMaxPhotoSize(index, &maxWidth, &maxHeight);
    return static_cast<KInt>(maxHeight);
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxHeight, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: open(deviceIndex, width, height)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_Open(KNativePointer self, KInt deviceIndex, KInt width, KInt height) {
    CAM_ERR("Open: idx=%d %dx%d", deviceIndex, width, height);
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) { CAM_ERR("Open: null state"); return -1; }

    std::lock_guard<std::mutex> lock(s->mutex);
    if (s->opened.load()) { CAM_ERR("Open: already opened"); return -1; }

    if (deviceIndex < 0) { CAM_ERR("Open: negative index"); return -1; }
    {
        std::lock_guard<std::mutex> devLock(CameraCaptureState::cachedDevicesMutex);
        if (deviceIndex >= static_cast<KInt>(CameraCaptureState::cachedDevices.size())) {
            CAM_ERR("Open: index %d out of range (size=%zu)", deviceIndex, CameraCaptureState::cachedDevices.size());
            return -1;
        }
    }

    // Create Camera Manager
    if (OH_Camera_GetCameraManager(&s->manager) != CAMERA_OK || !s->manager) {
        CAM_ERR("Open: failed to create Camera_Manager");
        s->cleanup();
        return -1;
    }

    // Get supported cameras
    if (OH_CameraManager_GetSupportedCameras(s->manager, &s->cameras, &s->cameraCount) != CAMERA_OK || !s->cameras) {
        CAM_ERR("Open: failed to get supported cameras");
        s->cleanup();
        return -1;
    }

    if (deviceIndex >= static_cast<KInt>(s->cameraCount)) {
        CAM_ERR("Open: index %d out of range (count=%u)", deviceIndex, s->cameraCount);
        s->cleanup();
        return -1;
    }

    // Create Camera Input
    Camera_Device* device = &s->cameras[deviceIndex];
    if (OH_CameraManager_CreateCameraInput(s->manager, device, &s->cameraInput) != CAMERA_OK || !s->cameraInput) {
        CAM_ERR("Open: failed to create Camera_Input");
        s->cleanup();
        return -1;
    }

    // Open Camera
    auto rc = OH_CameraInput_Open(s->cameraInput);
    if (rc != CAMERA_OK) {
        CAM_ERR("Open: OH_CameraInput_Open failed: %d", (int)rc);
        s->cleanup();
        return -1;
    }
    CAM_LOG("Open: Camera input opened OK");

    // Get output capability
    if (OH_CameraManager_GetSupportedCameraOutputCapability(s->manager, device, &s->outputCapability) != CAMERA_OK) {
        CAM_ERR("Open: failed to get output capability");
        s->cleanup();
        return -1;
    }

    // Find best preview profile
    s->selectedProfile = findBestPreviewProfile(s->outputCapability, width, height);
    int rawWidth = static_cast<int>(s->selectedProfile.size.width);
    int rawHeight = static_cast<int>(s->selectedProfile.size.height);

    // Read sensor orientation (default 0 if query fails)
    {
        uint32_t orientation = 0;
        if (OH_CameraDevice_GetCameraOrientation(device, &orientation) == CAMERA_OK) {
            s->sensorOrientation = static_cast<int>(orientation);
            // Normalize to nearest 90°
            s->sensorOrientation = ((s->sensorOrientation % 360) + 360) % 360;
            s->sensorOrientation = (s->sensorOrientation / 90) * 90;
        }
    }

    // Swap stored dimensions for 90/270° rotation so getWidth/getHeight reflect output.
    // This matches the Android Camera2 path.
    if (s->sensorOrientation == 90 || s->sensorOrientation == 270) {
        s->width = rawHeight;
        s->height = rawWidth;
    } else {
        s->width = rawWidth;
        s->height = rawHeight;
    }
    s->frameSize = static_cast<size_t>(s->width) * s->height * 4;

    CAM_ERR("Open: profile format=%d raw=%dx%d out=%dx%d rot=%d",
        s->selectedProfile.format, rawWidth, rawHeight, s->width, s->height, s->sensorOrientation);

    // Create Image Receiver (consumer surface for preview frames).
    // Use RAW profile dimensions — the camera HAL delivers frames at native
    // sensor orientation; rotation is handled in the image callback.
    if (OH_ImageReceiverOptions_Create(&s->imageReceiverOptions) != IMAGE_SUCCESS) {
        CAM_ERR("Open: failed to create ImageReceiverOptions");
        s->cleanup();
        return -1;
    }
    OH_ImageReceiverOptions_SetSize(s->imageReceiverOptions, {static_cast<uint32_t>(rawWidth), static_cast<uint32_t>(rawHeight)});
    OH_ImageReceiverOptions_SetCapacity(s->imageReceiverOptions, 2);

    if (OH_ImageReceiverNative_Create(s->imageReceiverOptions, &s->imageReceiver) != IMAGE_SUCCESS || !s->imageReceiver) {
        CAM_ERR("Open: failed to create ImageReceiverNative");
        s->cleanup();
        return -1;
    }

    // Get the surface ID from the image receiver
    uint64_t surfaceId = 0;
    if (OH_ImageReceiverNative_GetReceivingSurfaceId(s->imageReceiver, &surfaceId) != IMAGE_SUCCESS) {
        CAM_ERR("Open: failed to get surface ID");
        s->cleanup();
        return -1;
    }

    char surfaceIdStr[32];
    snprintf(surfaceIdStr, sizeof(surfaceIdStr), "%llu", (unsigned long long)surfaceId);
    CAM_ERR("Open: surfaceId=%s", surfaceIdStr);

    // Create native window from surface ID for buffer transform control
    OH_NativeWindow_CreateNativeWindowFromSurfaceId(surfaceId, &s->nativeWindow);
    if (s->nativeWindow) {
        OH_NativeWindow_NativeWindowHandleOpt(s->nativeWindow, SET_TRANSFORM,
            NATIVEBUFFER_ROTATE_NONE);
    }

    // Create Preview Output using the image receiver's surface
    if (OH_CameraManager_CreatePreviewOutput(s->manager, &s->selectedProfile, surfaceIdStr, &s->previewOutput) != CAMERA_OK || !s->previewOutput) {
        CAM_ERR("Open: failed to create PreviewOutput");
        s->cleanup();
        return -1;
    }
    CAM_LOG("Open: PreviewOutput created");

    // Create Capture Session
    if (OH_CameraManager_CreateCaptureSession(s->manager, &s->captureSession) != CAMERA_OK || !s->captureSession) {
        CAM_ERR("Open: failed to create CaptureSession");
        s->cleanup();
        return -1;
    }

    // Configure session
    if (OH_CaptureSession_BeginConfig(s->captureSession) != CAMERA_OK) {
        CAM_ERR("Open: BeginConfig failed");
        s->cleanup();
        return -1;
    }
    if (OH_CaptureSession_AddInput(s->captureSession, s->cameraInput) != CAMERA_OK) {
        CAM_ERR("Open: AddInput failed");
        s->cleanup();
        return -1;
    }
    if (OH_CaptureSession_AddPreviewOutput(s->captureSession, s->previewOutput) != CAMERA_OK) {
        CAM_ERR("Open: AddPreviewOutput failed");
        s->cleanup();
        return -1;
    }
    if (OH_CaptureSession_CommitConfig(s->captureSession) != CAMERA_OK) {
        CAM_ERR("Open: CommitConfig failed");
        s->cleanup();
        return -1;
    }

    // Allocate ring buffer (2× capacity: one frame being written + one being read)
    s->ring = std::make_unique<FrameRingBuffer>(s->frameSize * 2);
    s->opened.store(true);
    g_activeCameraState.store(s, std::memory_order_release);
    CAM_LOG("Open: success %dx%d format=%d", s->width, s->height, s->selectedProfile.format);
    return 0;
}
KOALA_INTEROP_DIRECT_4(CameraCapture_Open, KInt, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: close()
// ---------------------------------------------------------------------------

void impl_CameraCapture_Close(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    if (g_activeCameraState.load() == s) g_activeCameraState.store(nullptr, std::memory_order_release);
    s->cleanup();
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_Close, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: isOpen()
// ---------------------------------------------------------------------------

KBoolean impl_CameraCapture_IsOpen(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->opened.load() : false;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_IsOpen, KBoolean, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: captureStill(output, capacity, stillWidth, stillHeight). Captures
// a full-res still through a photo output attached to the running session
// (the still-capture counterpart of Android's full-res still reader): the
// photo profile closest to the request is captured as JPEG and decoded with
// decoder-side rotate/scale to exactly stillWidth x stillHeight RGBA —
// success always fills the caller's buffer. The output is attached once (on
// the first capture after open()); later captures are a single
// OH_PhotoOutput_Capture with no preview interruption. Falls back to a
// preview-res frame when the device lists no photo profiles.
// ---------------------------------------------------------------------------

// Rotate by the sensor orientation and nearest-neighbor scale the decoded
// RGBA photo to exactly stillWidth x stillHeight native-orientation pixels
// (the display dimensions are swapped for 90/270° sensors, like open()). One
// inverse-mapped loop covers all rotations. Now only the fallback for a
// decoder that ignores the requested size — decodeStillJpeg's fast path needs
// neither the rotation nor the rescale.
static bool transformStillToOutput(int rotation, const uint8_t* src,
                                   uint32_t srcWidth, uint32_t srcHeight,
                                   uint8_t* dst, int stillWidth, int stillHeight) {
    if (srcWidth == 0 || srcHeight == 0) return false;
    const int dstWidth = (rotation == 90 || rotation == 270) ? stillHeight : stillWidth;
    const int dstHeight = (rotation == 90 || rotation == 270) ? stillWidth : stillHeight;
    auto* dst32 = reinterpret_cast<uint32_t*>(dst);
    for (int y = 0; y < dstHeight; y++) {
        const double v = (y + 0.5) / dstHeight;
        for (int x = 0; x < dstWidth; x++) {
            const double u = (x + 0.5) / dstWidth;
            // Inverse rotation in normalized coordinates.
            double srcU = u;
            double srcV = v;
            if (rotation == 90) { srcU = v; srcV = 1.0 - u; }
            else if (rotation == 180) { srcU = 1.0 - u; srcV = 1.0 - v; }
            else if (rotation == 270) { srcU = 1.0 - v; srcV = u; }
            int sx = static_cast<int>(srcU * srcWidth - 0.5);
            int sy = static_cast<int>(srcV * srcHeight - 0.5);
            if (sx < 0) sx = 0;
            else if (sx >= static_cast<int>(srcWidth)) sx = static_cast<int>(srcWidth) - 1;
            if (sy < 0) sy = 0;
            else if (sy >= static_cast<int>(srcHeight)) sy = static_cast<int>(srcHeight) - 1;
            memcpy(&dst32[static_cast<size_t>(y) * dstWidth + x],
                   src + (static_cast<size_t>(sy) * srcWidth + sx) * 4, 4);
        }
    }
    return true;
}

// Decode the captured JPEG straight into `output` (a stillWidth x stillHeight
// RGBA buffer in native orientation). Rotation and scaling are pushed into
// the image decoder (OH_DecodingOptions_SetRotate + SetDesiredSize): it emits
// exactly the requested, already-rotated size, so the pixels stream directly
// into the caller's buffer — no full-resolution staging vector, no per-pixel
// rescale loop. transformStillToOutput remains only as the fallback for a
// decoder that ignores the requested size (staging then bounded by the decode
// target, not the sensor resolution). Takes rotation explicitly so it can run
// outside s->mutex: sensorOrientation is immutable after open().
static bool decodeStillJpeg(const uint8_t* jpeg, size_t jpegSize, int rotation,
                            uint8_t* output, int stillWidth, int stillHeight, size_t capacity) {
    OH_ImageSourceNative* source = nullptr;
    if (OH_ImageSourceNative_CreateFromData(const_cast<uint8_t*>(jpeg), jpegSize, &source) != IMAGE_SUCCESS || !source) {
        CAM_ERR("CaptureStill: CreateFromData failed");
        return false;
    }
    OH_DecodingOptions* options = nullptr;
    OH_DecodingOptions_Create(&options);
    OH_DecodingOptions_SetPixelFormat(options, PIXEL_FORMAT_RGBA_8888);
    // The decoder rotates clockwise — the same direction as the preview
    // callback's rotation loops. Desired size is in native orientation
    // (swapped for 90/270° sensors, the buffer-layout convention of open()).
    const bool swapped = (rotation == 90 || rotation == 270);
    Image_Size desiredSize{};
    desiredSize.width = swapped ? static_cast<uint32_t>(stillHeight) : static_cast<uint32_t>(stillWidth);
    desiredSize.height = swapped ? static_cast<uint32_t>(stillWidth) : static_cast<uint32_t>(stillHeight);
    if (options) {
        OH_DecodingOptions_SetRotate(options, static_cast<float>(rotation));
        OH_DecodingOptions_SetDesiredSize(options, &desiredSize);
    }
    OH_PixelmapNative* pixelmap = nullptr;
    bool decoded = false;
    if (options && OH_ImageSourceNative_CreatePixelmap(source, options, &pixelmap) == IMAGE_SUCCESS && pixelmap) {
        OH_Pixelmap_ImageInfo* info = nullptr;
        OH_PixelmapImageInfo_Create(&info);
        if (info && OH_PixelmapNative_GetImageInfo(pixelmap, info) == IMAGE_SUCCESS) {
            uint32_t width = 0;
            uint32_t height = 0;
            OH_PixelmapImageInfo_GetWidth(info, &width);
            OH_PixelmapImageInfo_GetHeight(info, &height);
            if (width > 0 && height > 0) {
                const size_t pixelBytes = static_cast<size_t>(width) * height * 4;
                if (width == desiredSize.width && height == desiredSize.height && pixelBytes <= capacity) {
                    // Fast path: the decoder produced exactly the target size.
                    size_t readSize = pixelBytes;
                    decoded = OH_PixelmapNative_ReadPixels(pixelmap, output, &readSize) == IMAGE_SUCCESS &&
                              readSize >= pixelBytes;
                    if (!decoded) CAM_ERR("CaptureStill: ReadPixels failed (want %zu got %zu)", pixelBytes, readSize);
                } else {
                    std::vector<uint8_t> rgba(pixelBytes);
                    size_t readSize = pixelBytes;
                    if (OH_PixelmapNative_ReadPixels(pixelmap, rgba.data(), &readSize) == IMAGE_SUCCESS &&
                        readSize >= pixelBytes) {
                        decoded = transformStillToOutput(rotation, rgba.data(), width, height, output, stillWidth, stillHeight);
                    } else {
                        CAM_ERR("CaptureStill: ReadPixels failed (want %zu got %zu)", pixelBytes, readSize);
                    }
                }
            }
        }
        if (info) OH_PixelmapImageInfo_Release(info);
        OH_PixelmapNative_Release(pixelmap);
    } else {
        CAM_ERR("CaptureStill: CreatePixelmap failed");
    }
    if (options) OH_DecodingOptions_Release(options);
    OH_ImageSourceNative_Release(source);
    return decoded;
}

// Legacy fallback when the device lists no photo profiles: grab one frame at
// the preview resolution through the preview image receiver. Called with
// s->mutex held.
static KInt captureStillPreviewRes(CameraCaptureState* s, uint8_t* out, KInt capacity) {
    s->frameReady.store(false);
    OH_ImageReceiverNative_On(s->imageReceiver, onImageReceiverCallback);
    auto rc = OH_CaptureSession_Start(s->captureSession);
    if (rc != CAMERA_OK) {
        CAM_LOG("CaptureStill: Start failed: %d", (int)rc);
        return -1;
    }
    {
        std::unique_lock<std::mutex> lk(s->captureMutex);
        s->captureCond.wait_for(lk, std::chrono::seconds(5), [s]() {
            return s->frameReady.load() || !s->opened.load();
        });
    }
    // Read from ring buffer — only a complete frame. A partial read would
    // desync the ring's byte stream for every later ReadFrame caller.
    size_t avail = s->ring ? s->ring->available() : 0;
    KInt result = -1;
    if (s->ring && avail >= s->frameSize &&
        static_cast<size_t>(capacity) >= s->frameSize) {
        result = static_cast<KInt>(s->ring->read(out, s->frameSize));
    }
    OH_CaptureSession_Stop(s->captureSession);
    OH_ImageReceiverNative_Off(s->imageReceiver);
    return result;
}

KInt impl_CameraCapture_CaptureStill(KNativePointer self, KNativePointer output, KInt capacity, KInt stillWidth, KInt stillHeight) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->opened.load() || !output || capacity <= 0 || stillWidth <= 0 || stillHeight <= 0) return -1;
    const int64_t stillBytes = static_cast<int64_t>(stillWidth) * stillHeight * 4;
    if (stillBytes > static_cast<int64_t>(capacity)) return -1;
    auto* out = reinterpret_cast<uint8_t*>(output);

    std::unique_lock<std::mutex> lock(s->mutex);
    if (s->stillInProgress.exchange(true)) { CAM_LOG("CaptureStill: already in progress"); return -1; }
    // Release the in-progress flag on every exit path — cleanup() does NOT
    // clear it: a close() during a capture must leave the flag held until
    // this capture unwinds, or a captureStill() on the reused state could
    // enter while the old one still owns the JPEG slot.
    struct StillGuard {
        CameraCaptureState* state;
        ~StillGuard() { state->stillInProgress.store(false); }
    } stillGuard{s};

    const Camera_Profile photoProfile = findBestPhotoProfile(s->outputCapability, stillWidth, stillHeight);
    if (photoProfile.size.width == 0 || photoProfile.size.height == 0) {
        return captureStillPreviewRes(s, out, capacity);
    }

    // Create the photo output once per open(). WithoutSurface delivers the
    // JPEG to our PhotoAvailable callback — no receiver surface to size or
    // drain. The preview mirror transform (a window property) does not apply
    // to the photo pipeline; stills come out unmirrored, like platform
    // camera apps.
    if (!s->stillPhotoOutput) {
        if (OH_CameraManager_CreatePhotoOutputWithoutSurface(s->manager, &photoProfile, &s->stillPhotoOutput) != CAMERA_OK || !s->stillPhotoOutput) {
            CAM_ERR("CaptureStill: CreatePhotoOutputWithoutSurface failed");
            return -1;
        }
        if (OH_PhotoOutput_RegisterPhotoAvailableCallback(s->stillPhotoOutput, onPhotoAvailable) != CAMERA_OK) {
            CAM_ERR("CaptureStill: RegisterPhotoAvailableCallback failed");
            detachStillOutput(s);
            return -1;
        }
    }

    // One-time session attach. The camera service allows a single session per
    // device, so unlike Android's second session this briefly interrupts the
    // preview (Stop → config → Start); only the first capture after open()
    // pays it. On failure the output is removed and released — the next
    // capture retries from a clean slate.
    if (!s->stillPhotoAttached) {
        const bool wasStreaming = s->streaming.load();
        OH_CaptureSession_Stop(s->captureSession);
        if (OH_CaptureSession_BeginConfig(s->captureSession) != CAMERA_OK ||
            OH_CaptureSession_AddPhotoOutput(s->captureSession, s->stillPhotoOutput) != CAMERA_OK ||
            OH_CaptureSession_CommitConfig(s->captureSession) != CAMERA_OK ||
            (wasStreaming && OH_CaptureSession_Start(s->captureSession) != CAMERA_OK)) {
            CAM_ERR("CaptureStill: photo attach failed");
            if (s->captureSession) {
                // Error codes ignored: a restore after a failed Add must
                // still commit.
                OH_CaptureSession_BeginConfig(s->captureSession);
                OH_CaptureSession_RemovePhotoOutput(s->captureSession, s->stillPhotoOutput);
                OH_CaptureSession_CommitConfig(s->captureSession);
                if (wasStreaming && s->opened.load()) OH_CaptureSession_Start(s->captureSession);
            }
            detachStillOutput(s);
            return -1;
        }
        s->stillPhotoAttached = true;
        // Refeed the stall watchdog: the ring goes dry while the preview
        // stream is interrupted by the reconfiguration.
        s->lastFrameMs.store(ohosNowMs());
    }

    // Arm: drop the stale JPEG, then route the callback to this state.
    {
        std::lock_guard<std::mutex> lock(s->captureMutex);
        s->stillJpeg.clear();
        s->stillJpegReady.store(false);
    }
    {
        std::lock_guard<std::mutex> lock(g_stillHandoffMutex);
        g_stillCameraState.store(s, std::memory_order_release);
    }
    if (OH_PhotoOutput_Capture(s->stillPhotoOutput) != CAMERA_OK) {
        CAM_ERR("CaptureStill: Capture failed");
        unrouteStillCallbacks(s);
        return -1;
    }

    // Wait without holding s->mutex so close()/stopStream() stay live during
    // the capture (Android pattern). A racing close() cuts the routing via
    // detachStillOutput(), whose drain also guarantees no callback touches
    // the state after cleanup.
    lock.unlock();
    {
        std::unique_lock<std::mutex> lk(s->captureMutex);
        s->captureCond.wait_for(lk, std::chrono::seconds(5), [s]() {
            return s->stillJpegReady.load() || !s->opened.load();
        });
    }
    lock.lock();

    // Disarm the routing; the one-shot check in the callback plus the null
    // routing stop any late duplicate delivery from clobbering the next
    // capture.
    unrouteStillCallbacks(s);

    // Move the JPEG out under captureMutex: a late duplicate PhotoAvailable
    // delivery (beyond the one-shot check) must never write the vector while
    // the decode below reads it, nor while the next capture clears it.
    std::vector<uint8_t> jpeg;
    {
        std::lock_guard<std::mutex> lock(s->captureMutex);
        jpeg.swap(s->stillJpeg);
    }
    if (!s->stillJpegReady.load() || jpeg.empty()) {
        CAM_ERR("CaptureStill: no photo delivered within timeout");
        return -1;
    }

    // Decode outside s->mutex (a full-res JPEG decode takes hundreds of ms):
    // rotation is immutable after open(), and the JPEG copy above is the only
    // state the decode reads.
    const int rotation = s->sensorOrientation;
    lock.unlock();
    if (!decodeStillJpeg(jpeg.data(), jpeg.size(), rotation, out, stillWidth, stillHeight,
                         static_cast<size_t>(capacity))) {
        CAM_ERR("CaptureStill: decode failed");
        return -1;
    }
    CAM_LOG("CaptureStill: photo %ux%u jpeg=%zu -> %dx%d rgba",
            photoProfile.size.width, photoProfile.size.height, jpeg.size(), stillWidth, stillHeight);
    return static_cast<KInt>(stillBytes);
}
KOALA_INTEROP_DIRECT_5(CameraCapture_CaptureStill, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: startStream()
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_StartStream(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->opened.load()) { CAM_ERR("StartStream: invalid state"); return -1; }

    std::lock_guard<std::mutex> lock(s->mutex);

    OH_ImageReceiverNative_On(s->imageReceiver, onImageReceiverCallback);
    CAM_LOG("StartStream: image receiver callback registered");
    auto rc = OH_CaptureSession_Start(s->captureSession);
    if (rc != CAMERA_OK) {
        CAM_ERR("StartStream: CaptureSession_Start failed: %d", (int)rc);
        return -1;
    }

    s->streaming.store(true);
    // Seed the stall watchdog: a session that dies before delivering its
    // first frame is reported dead after STALLED_STREAM_MS too.
    s->lastFrameMs.store(ohosNowMs());
    CAM_LOG("StartStream: success");
    return 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_StartStream, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: readFrame(output, capacity)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_ReadFrame(KNativePointer self, KNativePointer output, KInt capacity) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->ring || !output || capacity <= 0) return -1;

    // Only return data when a complete frame is available.
    // Partial frames produce split/stitched images and must be rejected.
    if (s->ring->available() < static_cast<size_t>(s->frameSize)) {
        // Stall watchdog (see STALLED_STREAM_MS): the service stopped
        // delivering. Report dead so the ETS layer reopens the capture
        // instead of polling an empty ring forever.
        if (s->streaming.load() &&
            ohosNowMs() - s->lastFrameMs.load() > STALLED_STREAM_MS) {
            CAM_ERR("ReadFrame: no frame for %lld ms while streaming; reporting stream dead",
                static_cast<long long>(ohosNowMs() - s->lastFrameMs.load()));
            return -2;
        }
        return 0;
    }

    // Drain stale frames: skip all but the most recent complete frame.
    // Without this, readFrame is FIFO — if 3 frames are queued, we'd render
    // the oldest one (~100ms stale at 30fps). Draining eliminates queuing latency.
    while (s->ring->available() >= static_cast<size_t>(s->frameSize) * 2) {
        uint8_t discard[4096];
        size_t remaining = s->frameSize;
        while (remaining > 0) {
            size_t chunk = std::min(remaining, sizeof(discard));
            s->ring->read(discard, chunk);
            remaining -= chunk;
        }
    }

    auto* out = reinterpret_cast<uint8_t*>(output);
    size_t toRead = std::min(static_cast<size_t>(capacity), static_cast<size_t>(s->frameSize));
    return static_cast<KInt>(s->ring->read(out, toRead));
}
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadFrame, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: stopStream()
// ---------------------------------------------------------------------------

void impl_CameraCapture_StopStream(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;

    std::lock_guard<std::mutex> lock(s->mutex);
    s->streaming.store(false);

    auto* d = s->hasFrameDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);

    if (s->captureSession) {
        OH_CaptureSession_Stop(s->captureSession);
    }
    if (s->imageReceiver) {
        OH_ImageReceiverNative_Off(s->imageReceiver);
    }
    // No frameMutex needed: OH_ImageReceiverNative_Off unregistered the callback
    // above, so no in-flight callback can write to the ring concurrently.
    if (s->ring) s->ring->reset();
    CAM_LOG("StopStream: done");
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_StopStream, KNativePointer)

void impl_CameraCapture_SetMirrorFilter(KNativePointer self, KBoolean mirrored) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->nativeWindow) return;
    OH_NativeWindow_NativeWindowHandleOpt(s->nativeWindow, SET_TRANSFORM,
        mirrored ? NATIVEBUFFER_FLIP_H : NATIVEBUFFER_ROTATE_NONE);
}
KOALA_INTEROP_DIRECT_V2(CameraCapture_SetMirrorFilter, KNativePointer, KBoolean)

// ---------------------------------------------------------------------------
// Interop: hasFrame() - Deferred Promise pattern
// ---------------------------------------------------------------------------

KVMObjectHandle impl_CameraCapture_HasFrame(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return nullptr;
    KVMObjectHandle result = nullptr;

    auto* current = s->hasFrameDeferred.exchange(nullptr);
    if (current) current->reject(current, "Superseded");

    if (s->ring && s->ring->available() > 0) {
        KVMDeferred* deferred = CreateDeferred(vmContext, &result);
        deferred->resolve(deferred, nullptr, 0);
        return result;
    }

    KVMDeferred* deferred = CreateDeferred(vmContext, &result);
    s->hasFrameDeferred.store(deferred);
    return result;
}
KOALA_INTEROP_CTX_1(CameraCapture_HasFrame, KVMObjectHandle, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: unblockHasFrame()
// ---------------------------------------------------------------------------

void impl_CameraCapture_UnblockHasFrame(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    auto* d = s->hasFrameDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_UnblockHasFrame, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getWidth(), getHeight()
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetWidth(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->width : 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetWidth, KInt, KNativePointer)

KInt impl_CameraCapture_GetHeight(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->height : 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetHeight, KInt, KNativePointer)

// The decoder is asked for exactly the requested size and the capture fails
// otherwise, so a photo still is never short; the only short read is the
// preview-resolution fallback, which the ETS facade already labels with the
// preview dimensions — no "actual" size to report.
KInt impl_CameraCapture_GetLastStillWidth(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetLastStillWidth, KInt, KNativePointer)

KInt impl_CameraCapture_GetLastStillHeight(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetLastStillHeight, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: isValidDevicePath()
// ---------------------------------------------------------------------------

KBoolean impl_CameraCapture_IsValidDevicePath(const KStringPtr& path) {
    if (!path.c_str()) return false;
    return strlen(path.c_str()) > 0;
}
KOALA_INTEROP_1(CameraCapture_IsValidDevicePath, KBoolean, KStringPtr)

// Y-plane access — no longer used; always returns 0/false.
KInt impl_CameraCapture_ReadYPlane(KNativePointer, KNativePointer, KInt) { return 0; }
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadYPlane, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_CameraCapture_GetYStride(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetYStride, KInt, KNativePointer)

KBoolean impl_CameraCapture_HasYuv(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(CameraCapture_HasYuv, KBoolean, KNativePointer)

#elif defined(KOALA_IOS)
// iOS AVFoundation implementation lives in CameraCaptureIOS.cc (compiled as
// Objective-C++ only on iOS). No symbols are defined here on iOS.
#else // !KOALA_ANDROID && !KOALA_IOS && !KOALA_LINUX && !KOALA_OHOS - stub implementations

KNativePointer impl_CameraCapture_GetFinalizer() { return fnPtr<void>(nullptr); }
KOALA_INTEROP_DIRECT_0(CameraCapture_GetFinalizer, KNativePointer)

KNativePointer impl_CameraCapture_Create() { return nullptr; }
KOALA_INTEROP_DIRECT_0(CameraCapture_Create, KNativePointer)

KInt impl_CameraCapture_GetDeviceCount() { return 0; }
KOALA_INTEROP_DIRECT_0(CameraCapture_GetDeviceCount, KInt)

KStringPtr impl_CameraCapture_GetDeviceName(KInt) { return KStringPtr(""); }
KOALA_INTEROP_1(CameraCapture_GetDeviceName, KStringPtr, KInt)

KInt impl_CameraCapture_GetDevicePosition(KInt) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetDevicePosition, KInt, KInt)
KInt impl_CameraCapture_GetMaxWidth(KInt) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxWidth, KInt, KInt)

KInt impl_CameraCapture_GetMaxHeight(KInt) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxHeight, KInt, KInt)

KInt impl_CameraCapture_Open(KNativePointer, KInt, KInt, KInt) { return -1; }
KOALA_INTEROP_DIRECT_4(CameraCapture_Open, KInt, KNativePointer, KInt, KInt, KInt)

void impl_CameraCapture_Close(KNativePointer) {}
KOALA_INTEROP_DIRECT_V1(CameraCapture_Close, KNativePointer)

KBoolean impl_CameraCapture_IsOpen(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(CameraCapture_IsOpen, KBoolean, KNativePointer)

KInt impl_CameraCapture_CaptureStill(KNativePointer, KNativePointer, KInt, KInt, KInt) { return -1; }
KOALA_INTEROP_DIRECT_5(CameraCapture_CaptureStill, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt)

KInt impl_CameraCapture_StartStream(KNativePointer) { return -1; }
KOALA_INTEROP_DIRECT_1(CameraCapture_StartStream, KInt, KNativePointer)

KInt impl_CameraCapture_ReadFrame(KNativePointer, KNativePointer, KInt) { return -1; }
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadFrame, KInt, KNativePointer, KNativePointer, KInt)

void impl_CameraCapture_StopStream(KNativePointer) {}
KOALA_INTEROP_DIRECT_V1(CameraCapture_StopStream, KNativePointer)
void impl_CameraCapture_SetMirrorFilter(KNativePointer, KBoolean) {
    // Platform-specific: Android uses ANativeWindow_setBuffersTransform above;
    // OHOS uses OH_NativeWindow_NativeWindowHandleOpt below.
    // Generic stub: no window to transform.
}
KOALA_INTEROP_DIRECT_V2(CameraCapture_SetMirrorFilter, KNativePointer, KBoolean)

KVMObjectHandle impl_CameraCapture_HasFrame(KVMContext, KNativePointer) { return nullptr; }
KOALA_INTEROP_CTX_1(CameraCapture_HasFrame, KVMObjectHandle, KNativePointer)

void impl_CameraCapture_UnblockHasFrame(KNativePointer) {}
KOALA_INTEROP_DIRECT_V1(CameraCapture_UnblockHasFrame, KNativePointer)

KInt impl_CameraCapture_GetWidth(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetWidth, KInt, KNativePointer)

KInt impl_CameraCapture_GetHeight(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetHeight, KInt, KNativePointer)

KInt impl_CameraCapture_GetLastStillWidth(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetLastStillWidth, KInt, KNativePointer)

KInt impl_CameraCapture_GetLastStillHeight(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetLastStillHeight, KInt, KNativePointer)

KBoolean impl_CameraCapture_IsValidDevicePath(const KStringPtr&) { return false; }
KOALA_INTEROP_1(CameraCapture_IsValidDevicePath, KBoolean, KStringPtr)

KInt impl_CameraCapture_ReadYPlane(KNativePointer, KNativePointer, KInt) { return 0; }
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadYPlane, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_CameraCapture_GetYStride(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetYStride, KInt, KNativePointer)

KBoolean impl_CameraCapture_HasYuv(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(CameraCapture_HasYuv, KBoolean, KNativePointer)

#endif // KOALA_ANDROID
