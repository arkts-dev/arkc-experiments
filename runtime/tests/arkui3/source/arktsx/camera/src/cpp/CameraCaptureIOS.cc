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

// iOS AVFoundation camera backend. Compiled as Objective-C++ with ARC enabled
// (see meson.build: the .cc extension is forced through `-x objective-c++`).
// Lives in its own translation unit so the Linux/macOS/OHOS/Android branches in
// CameraCapture.cc are untouched and never see Objective-C++.

#include "camera-interop.h"
#include "ring-buffer.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#ifdef KOALA_IOS

#define CAM_LOG(fmt, ...) LOGI(fmt, ##__VA_ARGS__)
#define CAM_ERR(fmt, ...) LOGE(fmt, ##__VA_ARGS__)

// When streaming but no complete frame arrived for this long, ReadFrame reports
// the stream dead (negative) so the ETS layer reopens the capture — the same
// contract as the Android/OHOS/desktop paths.
static constexpr int64_t STALLED_STREAM_MS = 2000;

static int64_t nowMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

struct CameraCaptureState;

static void handleVideoFrame(CameraCaptureState* state, CMSampleBufferRef sampleBuffer);
static void handlePhoto(CameraCaptureState* state, AVCapturePhoto* photo, NSError* error);

// Single delegate serves both the video-data output and the photo output. The
// delegate holds a raw (assign) pointer back to the C++ state; the state holds
// a strong reference to the delegate, so there is no retain cycle.
@interface CameraSampleBufferDelegate
    : NSObject <AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate>
@property(nonatomic, assign) CameraCaptureState* state;
@end

@implementation CameraSampleBufferDelegate

- (void)captureOutput:(AVCaptureOutput*)output
    didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
           fromConnection:(AVCaptureConnection*)connection {
    (void)output;
    (void)connection;
    handleVideoFrame(self.state, sampleBuffer);
}

- (void)captureOutput:(AVCapturePhotoOutput*)output
    didFinishProcessingPhoto:(AVCapturePhoto*)photo
                       error:(NSError*)error {
    (void)output;
    handlePhoto(self.state, photo, error);
}

@end

struct CameraCaptureState {
    AVCaptureSession* session{nullptr};
    AVCaptureDeviceInput* input{nullptr};
    AVCaptureVideoDataOutput* videoOutput{nullptr};
    AVCapturePhotoOutput* photoOutput{nullptr};
    CameraSampleBufferDelegate* delegate{nullptr};

    int width{0};
    int height{0};
    size_t frameSize{0};
    std::atomic<bool> opened{false};
    std::atomic<bool> streaming{false};
    std::atomic<bool> mirrorFilter{false};
    std::atomic<int64_t> lastFrameMs{0};

    std::unique_ptr<FrameRingBuffer> ring;
    std::vector<uint8_t> rgbaScratch;
    std::mutex frameMutex;

    std::atomic<KVMDeferred*> hasFrameDeferred{nullptr};
    std::mutex mutex;

    std::mutex captureMutex;
    std::condition_variable captureCond;
    std::atomic<bool> stillReady{false};
    std::vector<uint8_t> stillRgba;
    int stillRequestedWidth{0};
    int stillRequestedHeight{0};

    struct DeviceInfo {
        std::string id;
        std::string name;
        int position; // 0=unspecified, 1=front, 2=back
    };
    static std::vector<DeviceInfo> cachedDevices;
    static std::mutex cachedDevicesMutex;

    void cleanup() {
        opened.store(false);
        streaming.store(false);
        stillReady.store(false);

        auto* d = hasFrameDeferred.exchange(nullptr);
        if (d) d->resolve(d, nullptr, 0);
        captureCond.notify_all();

        if (session) [session stopRunning];
        if (videoOutput) [videoOutput setSampleBufferDelegate:nil queue:nil];
        if (delegate) delegate.state = nullptr;

        // ARC releases these on assignment.
        session = nil;
        input = nil;
        videoOutput = nil;
        photoOutput = nil;
        delegate = nil;

        if (ring) ring->reset();
    }

    ~CameraCaptureState() { cleanup(); }
};

std::vector<CameraCaptureState::DeviceInfo> CameraCaptureState::cachedDevices;
std::mutex CameraCaptureState::cachedDevicesMutex;

// All video capture devices (front + back). AVCaptureDeviceDiscoverySession is
// the non-deprecated replacement for -[AVCaptureDevice devicesWithMediaType:].
static NSArray<AVCaptureDevice*>* videoDevices() {
    AVCaptureDeviceDiscoverySession* discoverySession = [AVCaptureDeviceDiscoverySession
        discoverySessionWithDeviceTypes:@[
            AVCaptureDeviceTypeBuiltInWideAngleCamera,
            AVCaptureDeviceTypeBuiltInUltraWideCamera,
            AVCaptureDeviceTypeBuiltInTelephotoCamera,
            AVCaptureDeviceTypeBuiltInTrueDepthCamera,
        ]
                               mediaType:AVMediaTypeVideo
                                position:AVCaptureDevicePositionUnspecified];
    return discoverySession.devices;
}

static void refreshDeviceList() {
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    if (!CameraCaptureState::cachedDevices.empty()) return;

    NSArray<AVCaptureDevice*>* devices = videoDevices();
    for (AVCaptureDevice* device in devices) {
        CameraCaptureState::DeviceInfo info;
        const char* name = device.localizedName.UTF8String ?: "";
        info.name = name;
        info.id = name; // The ArkTS layer matches on name (getDeviceName), not a numeric id.
        if (device.position == AVCaptureDevicePositionFront) info.position = 1;
        else if (device.position == AVCaptureDevicePositionBack) info.position = 2;
        else info.position = 0;
        CameraCaptureState::cachedDevices.push_back(std::move(info));
    }
}

static void handleVideoFrame(CameraCaptureState* state, CMSampleBufferRef sampleBuffer) {
    if (!state || !state->streaming.load()) return;

    CVImageBufferRef imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!imageBuffer) return;

    CVPixelBufferLockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);
    size_t bufWidth = CVPixelBufferGetWidth(imageBuffer);
    size_t bufHeight = CVPixelBufferGetHeight(imageBuffer);
    size_t bytesPerRow = CVPixelBufferGetBytesPerRow(imageBuffer);
    uint8_t* base = (uint8_t*)CVPixelBufferGetBaseAddress(imageBuffer);
    OSType pixelFormat = CVPixelBufferGetPixelFormatType(imageBuffer);

    bool flip = state->mirrorFilter.load();

    {
        std::lock_guard<std::mutex> lock(state->frameMutex);
        // Negotiated dimensions may differ from the requested ones (session
        // preset). Recompute on first delivery so getWidth/getHeight and the
        // ETS layer's frameSize agree with the bytes actually written.
        if ((int)bufWidth != state->width || (int)bufHeight != state->height) {
            state->width = (int)bufWidth;
            state->height = (int)bufHeight;
            state->frameSize = bufWidth * bufHeight * 4;
        }
        if (state->rgbaScratch.size() < state->frameSize) state->rgbaScratch.resize(state->frameSize);
        uint8_t* dst = state->rgbaScratch.data();

        if (pixelFormat == kCVPixelFormatType_32BGRA) {
            for (size_t y = 0; y < bufHeight; y++) {
                const uint8_t* srcRow = base + y * bytesPerRow;
                uint8_t* dstRow = dst + y * bufWidth * 4;
                for (size_t x = 0; x < bufWidth; x++) {
                    size_t srcX = flip ? (bufWidth - 1 - x) : x;
                    const uint8_t* src = srcRow + srcX * 4;
                    uint8_t* d = dstRow + x * 4;
                    d[0] = src[2]; // R
                    d[1] = src[1]; // G
                    d[2] = src[0]; // B
                    d[3] = 0xFF;   // A (opaque)
                }
            }
        } else {
            std::memset(dst, 0, state->frameSize);
        }

        if (state->ring) state->ring->write(dst, state->frameSize);
        state->lastFrameMs.store(nowMs(), std::memory_order_release);
    }

    CVPixelBufferUnlockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);

    auto* d = state->hasFrameDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);
}

static void handlePhoto(CameraCaptureState* state, AVCapturePhoto* photo, NSError* error) {
    if (!state) return;

    CGImageRef image = photo ? photo.CGImageRepresentation : nil;
    if (!image || error) {
        std::lock_guard<std::mutex> lock(state->captureMutex);
        state->stillReady.store(true);
        state->captureCond.notify_one();
        return;
    }

    size_t outW = CGImageGetWidth(image);
    size_t outH = CGImageGetHeight(image);
    {
        std::lock_guard<std::mutex> lock(state->captureMutex);
        if (state->stillRequestedWidth > 0 && state->stillRequestedHeight > 0) {
            outW = (size_t)state->stillRequestedWidth;
            outH = (size_t)state->stillRequestedHeight;
        }
    }

    // Draw into an RGBA8888 (big-endian byte order => R,G,B,A) context. The
    // alpha byte is skipped by the bitmap context, so pre-fill it to opaque.
    std::vector<uint8_t> rgba(outW * outH * 4, 0);
    for (size_t i = 3; i < rgba.size(); i += 4) rgba[i] = 0xFF;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(rgba.data(), outW, outH, 8, outW * 4, colorSpace,
                                                 kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    if (context) {
        CGContextDrawImage(context, CGRectMake(0, 0, outW, outH), image);
        CGContextRelease(context);
    }
    CGColorSpaceRelease(colorSpace);

    {
        std::lock_guard<std::mutex> lock(state->captureMutex);
        state->stillRgba = std::move(rgba);
        state->stillReady.store(true);
    }
    state->captureCond.notify_one();
}

// ---------------------------------------------------------------------------
// Interop: getFinalizer / create
// ---------------------------------------------------------------------------

static void deleteCapture(CameraCaptureState* s) { delete s; }
KNativePointer impl_CameraCapture_GetFinalizer() {
    return fnPtr<CameraCaptureState>(&deleteCapture);
}
KOALA_INTEROP_DIRECT_0(CameraCapture_GetFinalizer, KNativePointer)

KNativePointer impl_CameraCapture_Create() {
    return reinterpret_cast<KNativePointer>(new CameraCaptureState());
}
KOALA_INTEROP_DIRECT_0(CameraCapture_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getDeviceCount / getDeviceName / getDevicePosition
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_GetDeviceCount() {
    refreshDeviceList();
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    return static_cast<KInt>(CameraCaptureState::cachedDevices.size());
}
KOALA_INTEROP_DIRECT_0(CameraCapture_GetDeviceCount, KInt)

KStringPtr impl_CameraCapture_GetDeviceName(KInt index) {
    refreshDeviceList();
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    if (index < 0 || index >= static_cast<KInt>(CameraCaptureState::cachedDevices.size()))
        return KStringPtr("");
    return KStringPtr(CameraCaptureState::cachedDevices[index].name.c_str());
}
KOALA_INTEROP_1(CameraCapture_GetDeviceName, KStringPtr, KInt)

KInt impl_CameraCapture_GetDevicePosition(KInt index) {
    refreshDeviceList();
    std::lock_guard<std::mutex> lock(CameraCaptureState::cachedDevicesMutex);
    if (index < 0 || index >= static_cast<KInt>(CameraCaptureState::cachedDevices.size()))
        return 0;
    return CameraCaptureState::cachedDevices[index].position;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_GetDevicePosition, KInt, KInt)

// Full-res still size is queried at capture time; return 0 (unknown), matching
// the IDL contract ("Android only; 0 elsewhere").
KInt impl_CameraCapture_GetMaxWidth(KInt) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxWidth, KInt, KInt)

KInt impl_CameraCapture_GetMaxHeight(KInt) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetMaxHeight, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: open(deviceIndex, width, height)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_Open(KNativePointer self, KInt deviceIndex, KInt width, KInt height) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);
    if (s->opened.load()) return -1;
    if (deviceIndex < 0 || width <= 0 || height <= 0) return -1;

    NSArray<AVCaptureDevice*>* devices = videoDevices();
    if (deviceIndex >= static_cast<KInt>(devices.count)) return -1;
    AVCaptureDevice* device = devices[deviceIndex];

    NSError* error = nil;
    AVCaptureDeviceInput* input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
    if (!input) {
        CAM_ERR("Open: deviceInputWithDevice failed: %s",
                error ? error.localizedDescription.UTF8String : "unknown");
        return -1;
    }

    AVCaptureSession* session = [[AVCaptureSession alloc] init];
    if (![session canAddInput:input]) return -1;
    [session addInput:input];

    NSString* preset = AVCaptureSessionPreset640x480;
    if (width >= 1280 || height >= 720) preset = AVCaptureSessionPreset1280x720;
    if (![session canSetSessionPreset:preset]) {
        preset = [session canSetSessionPreset:AVCaptureSessionPresetHigh]
                     ? AVCaptureSessionPresetHigh
                     : AVCaptureSessionPresetMedium;
    }
    [session setSessionPreset:preset];

    AVCaptureVideoDataOutput* videoOutput = [[AVCaptureVideoDataOutput alloc] init];
    videoOutput.videoSettings =
        @{ (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA) };
    videoOutput.alwaysDiscardsLateVideoFrames = YES;
    if (![session canAddOutput:videoOutput]) return -1;
    [session addOutput:videoOutput];

    // The video-data output delivers frames in the sensor's native landscape
    // orientation. The app locks the camera preview to portrait
    // (redrawer.requestOrientationLock), so rotate the connection to portrait —
    // without this the RGBA frames arrive sideways. videoOrientation handles the
    // front camera's mirrored sensor correctly on all devices; the iOS 17+
    // videoRotationAngle has a front-camera default quirk on newer iPads.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    AVCaptureConnection* videoConnection = [videoOutput connectionWithMediaType:AVMediaTypeVideo];
    if (videoConnection && [videoConnection isVideoOrientationSupported]) {
        videoConnection.videoOrientation = AVCaptureVideoOrientationPortrait;
    }
#pragma clang diagnostic pop

    AVCapturePhotoOutput* photoOutput = [[AVCapturePhotoOutput alloc] init];
    if ([session canAddOutput:photoOutput]) {
        [session addOutput:photoOutput];
    } else {
        photoOutput = nil;
    }

    CameraSampleBufferDelegate* delegate = [[CameraSampleBufferDelegate alloc] init];
    delegate.state = s;
    dispatch_queue_t queue = dispatch_queue_create("arktsx.camera.video", DISPATCH_QUEUE_SERIAL);
    [videoOutput setSampleBufferDelegate:delegate queue:queue];

    s->session = session;
    s->input = input;
    s->videoOutput = videoOutput;
    s->photoOutput = photoOutput;
    s->delegate = delegate;
    // Portrait rotation (90°) swaps the delivered frame dimensions: a 640x480
    // preset arrives as 480x640. Swap here so getWidth/getHeight and the ETS
    // frameSize agree before the first frame is delivered (mirrors Android's
    // sensorOrientation swap).
    s->width = height;
    s->height = width;
    s->frameSize = static_cast<size_t>(width) * height * 4;
    s->rgbaScratch.resize(s->frameSize);
    s->ring = std::make_unique<FrameRingBuffer>(s->frameSize * 2);
    s->lastFrameMs.store(nowMs(), std::memory_order_release);

    [session startRunning];
    s->opened.store(true);
    CAM_LOG("Open: device=%d %dx%d preset=%s", deviceIndex, width, height, preset.UTF8String);
    return 0;
}
KOALA_INTEROP_DIRECT_4(CameraCapture_Open, KInt, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: close / isOpen
// ---------------------------------------------------------------------------

void impl_CameraCapture_Close(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    s->cleanup();
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_Close, KNativePointer)

KBoolean impl_CameraCapture_IsOpen(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    return s ? s->opened.load() : false;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_IsOpen, KBoolean, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: captureStill(output, capacity, stillWidth, stillHeight)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_CaptureStill(KNativePointer self, KNativePointer output, KInt capacity,
                                     KInt stillWidth, KInt stillHeight) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->opened.load() || !s->photoOutput || !output || capacity <= 0) return -1;

    std::unique_lock<std::mutex> lock(s->captureMutex);
    s->stillReady.store(false);
    s->stillRgba.clear();
    s->stillRequestedWidth = stillWidth;
    s->stillRequestedHeight = stillHeight;

    AVCapturePhotoSettings* settings = [AVCapturePhotoSettings photoSettings];
    [s->photoOutput capturePhotoWithSettings:settings delegate:s->delegate];

    bool ready = s->captureCond.wait_for(lock, std::chrono::seconds(5),
                                         [&] { return s->stillReady.load(); });
    if (!ready || s->stillRgba.empty()) return -1;

    size_t bytes = s->stillRgba.size();
    if (bytes > static_cast<size_t>(capacity)) bytes = static_cast<size_t>(capacity);
    std::memcpy(output, s->stillRgba.data(), bytes);
    return static_cast<KInt>(bytes);
}
KOALA_INTEROP_DIRECT_5(CameraCapture_CaptureStill, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: startStream / readFrame / stopStream
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_StartStream(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->opened.load()) return -1;
    if (s->streaming.load()) return -1;
    if (s->ring) s->ring->reset();
    s->lastFrameMs.store(nowMs(), std::memory_order_release);
    s->streaming.store(true);
    return 0;
}
KOALA_INTEROP_DIRECT_1(CameraCapture_StartStream, KInt, KNativePointer)

KInt impl_CameraCapture_ReadFrame(KNativePointer self, KNativePointer output, KInt capacity) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s || !s->ring || !output || capacity <= 0) return -1;
    if (!s->streaming.load()) return -1;

    size_t avail = s->ring->available();
    if (avail == 0) {
        int64_t last = s->lastFrameMs.load(std::memory_order_acquire);
        if (nowMs() - last > STALLED_STREAM_MS) return -1;
        return 0;
    }
    size_t toRead = (avail < static_cast<size_t>(capacity)) ? avail : static_cast<size_t>(capacity);
    return static_cast<KInt>(s->ring->read(reinterpret_cast<uint8_t*>(output), toRead));
}
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadFrame, KInt, KNativePointer, KNativePointer, KInt)

void impl_CameraCapture_StopStream(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    s->streaming.store(false);
    auto* d = s->hasFrameDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_StopStream, KNativePointer)

void impl_CameraCapture_SetMirrorFilter(KNativePointer self, KBoolean mirrored) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    // Temporarily disabled on iOS: keep the mirror flag false so handleVideoFrame
    // never flips the frame horizontally. Re-enable by storing `mirrored` again.
    (void)mirrored;
    s->mirrorFilter.store(false);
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

void impl_CameraCapture_UnblockHasFrame(KNativePointer self) {
    auto* s = reinterpret_cast<CameraCaptureState*>(self);
    if (!s) return;
    auto* d = s->hasFrameDeferred.exchange(nullptr);
    if (d) d->resolve(d, nullptr, 0);
}
KOALA_INTEROP_DIRECT_V1(CameraCapture_UnblockHasFrame, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getWidth / getHeight / isValidDevicePath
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

KBoolean impl_CameraCapture_IsValidDevicePath(const KStringPtr& path) {
    if (!path.c_str()) return false;
    return strlen(path.c_str()) > 0;
}
KOALA_INTEROP_1(CameraCapture_IsValidDevicePath, KBoolean, KStringPtr)

// ---------------------------------------------------------------------------
// Interop: deprecated Y-plane access (always 0/false)
// ---------------------------------------------------------------------------

KInt impl_CameraCapture_ReadYPlane(KNativePointer, KNativePointer, KInt) { return 0; }
KOALA_INTEROP_DIRECT_3(CameraCapture_ReadYPlane, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_CameraCapture_GetYStride(KNativePointer) { return 0; }
KOALA_INTEROP_DIRECT_1(CameraCapture_GetYStride, KInt, KNativePointer)

KBoolean impl_CameraCapture_HasYuv(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(CameraCapture_HasYuv, KBoolean, KNativePointer)

#endif // KOALA_IOS
