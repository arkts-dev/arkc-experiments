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

#pragma once

#include <cstdio>
#include <vector>

#include "SkCanvas.h"
#include "SkPicture.h"
#include "SkData.h"
#include "SkStream.h"
#include "SkBitmap.h"
#include "encode/SkPngEncoder.h"
#include "encode/SkJpegEncoder.h"
#include "GrDirectContext.h"
#include "GrBackendSurface.h"
#include "SkColorSpace.h"
#include "SkSurface.h"

#include "graphics-interop.h"
#include "redrawer-data-base.h"
#include "drawing-worker.h"
#include "ganesh/SkSurfaceGanesh.h"
#include "include/gpu/ganesh/gl/GrGLDirectContext.h"

#ifndef SKOALA_USE_METAL
#include "gl/GrGLTypes.h"
#include "ganesh/gl/GrGLBackendSurface.h"
#include "include/gpu/ganesh/gl/GrGLInterface.h"
\
#ifndef ARKUI3_HEADLESS_ONLY
#ifdef KOALA_LINUX
#include "include/gpu/ganesh/gl/GrGLAssembleInterface.h"
#include <GLFW/glfw3.h>
#endif

#ifdef KOALA_MACOS
#include <OpenGL/gl.h>
#elif defined(KOALA_ANDROID)
#include <GLES3/gl3.h>
#elif defined(KOALA_LINUX)
#include <GL/gl.h>
#elif defined(SK_BUILD_FOR_OHOS)
#include "engine.h"
#endif
#endif // ARKUI3_HEADLESS_ONLY
#endif // SKOALA_USE_METAL



#ifdef KOALA_NAPI
#include <napi.h>
#endif

struct RedrawerData : public SkRefCntBase, public RedrawerDataBase {
    sk_sp<GrDirectContext> hwContext;
    GrBackendRenderTarget* renderTarget;
    sk_sp<SkColorSpace> srgb;
    sk_sp<SkSurface> surface;
    SkCanvas* canvas = nullptr;
    sk_sp<SkSurface> retainedSurface;  // offscreen retained render target for damage-based redraw
    // Encoded readback of retainedSurface produced by CaptureJob (see
    // Graphics_CaptureRetainedAsync) and drained by Graphics_TakeCapturedData.
    // Guarded by the RedrawerData lock like all GL-adjacent state.
    sk_sp<SkData> capturedPng;
    sk_sp<SkData> capturedJpeg;
    std::unique_ptr<SkMatrix> scaleMatrix;

    RedrawerData(KFloat scale, RedrawerPeerBase* peer, KNativePointer frame)
        : SkRefCntBase(),
          RedrawerDataBase{peer->getPhysicalWidth(peer->engine, frame),
                           peer->getPhysicalHeight(peer->engine, frame),
                           peer, frame, {}},
          renderTarget(nullptr) {
        LOGE("RedrawerData: constructor start, scale=%f, peer=%p, frame=%p, physicalWidth=%d, physicalHeight=%d\n", scale, peer, frame, physicalWidth, physicalHeight);
        peer->makeCurrent(peer->engine, frame);
        LOGE("RedrawerData: makeCurrent done\n");
#ifndef ARKUI3_HEADLESS_ONLY
#ifndef SKOALA_USE_METAL
        sk_sp<const GrGLInterface> nativeInterface(GrGLMakeNativeInterface());
        if (nativeInterface) {
            const char* standard = "Unknown";
            switch (nativeInterface->fStandard) {
                case kGL_GrGLStandard: standard = "GL"; break;
                case kGLES_GrGLStandard: standard = "GLES"; break;
                case kWebGL_GrGLStandard: standard = "WebGL"; break;
                case kNone_GrGLStandard: standard = "None"; break;
                default: standard = "Unknown"; break;
            }
            LOGE("RedrawerData: GrGLInterface standard: %s, validate: %d\n", standard, nativeInterface->validate());
        }
#endif
#endif
        srgb = SkColorSpace::MakeSRGB();
        if (peer->isHeadless && peer->isHeadless(peer->engine)) {
            // Headless mode: create software surface
            SkImageInfo info = SkImageInfo::MakeN32Premul(physicalWidth, physicalHeight);
            surface = SkSurfaces::Raster(info);
            if (!surface) {
                LOGE("RedrawerData: ERROR: Failed to create headless surface\n");
                return;
            }
            canvas = surface->getCanvas();
        }
#ifndef ARKUI3_HEADLESS_ONLY
        else {
#ifdef SKOALA_USE_METAL
        GrBackendRenderTarget* makeMetalRenderTarget(RedrawerPeerBase*, int, int);
        sk_sp<GrDirectContext> makeMetalContext(RedrawerPeerBase*);
        hwContext = makeMetalContext(peer);
        renderTarget = makeMetalRenderTarget(peer, physicalWidth, physicalHeight);
#else

#ifdef KOALA_LINUX
        if (glfwGetPlatform() != GLFW_PLATFORM_X11) {
            auto iface = GrGLMakeAssembledInterface(nullptr, [](void* ctx, const char* name) -> GrGLFuncPtr {
                return (GrGLFuncPtr)glfwGetProcAddress(name);
            });
            hwContext = GrDirectContexts::MakeGL(iface);
        } else {
            hwContext = GrDirectContexts::MakeGL();
        }
#else
        // TODO: check it if correct on macOS
        hwContext = GrDirectContexts::MakeGL();
#endif
        GrGLFramebufferInfo glInfo = { /* fbId */ 0,  0x8058 /* GR_GL_RGBA8 */ };
        renderTarget = new GrBackendRenderTarget;

        *renderTarget = GrBackendRenderTargets::MakeGL(physicalWidth, physicalHeight, 0, 8, glInfo);
        surface = SkSurfaces::WrapBackendRenderTarget(
            hwContext.get(),
            *renderTarget,
            GrSurfaceOrigin::kBottomLeft_GrSurfaceOrigin,
            SkColorType::kRGBA_8888_SkColorType,
            srgb,
            /* surfaceProps */ nullptr,
            /* RenderTargetReleaseProc */ nullptr,
            /* ReleaseContext */ nullptr
        );
        if (!surface) {
            LOGE("RedrawerData: ERROR: Failed to create Skia surface!\n");
            LOGE("  hwContext=%p (null? %d)\n", hwContext.get(), hwContext == nullptr);
            LOGE("  renderTarget valid=%d\n", renderTarget ? renderTarget->isValid() : -1);
            if (renderTarget && renderTarget->isValid()) {
                LOGE("  renderTarget dimensions: %d x %d\n",
                        renderTarget->width(), renderTarget->height());
                LOGE("  renderTarget sample count: %d\n", renderTarget->sampleCnt());
                LOGE("  renderTarget stencil bits: %d\n", renderTarget->stencilBits());
            }
        }
        if (!surface) {
            LOGE("RedrawerData: ERROR: Failed to create GPU surface, cannot render\n");
            return;
        }
        canvas = surface->getCanvas();
#endif
        }
#endif
        // Retained offscreen surface for damage-based partial redraw. Created from
        // the backbuffer so it shares its backend, color format and origin; this is
        // what lets us blit GPU→GPU (or raster→raster in headless) instead of
        // re-uploading a CPU bitmap every frame.
#ifdef SKOALA_USE_METAL
        if (surface) {
            retainedSurface = surface->makeSurface(physicalWidth, physicalHeight);
        } else if (hwContext) {
            // Metal has no persistent backbuffer here — the drawable is wrapped
            // per frame in DrawJob::Execute — so allocate the retained surface as
            // a GPU render target on the same Metal context. TopLeft origin and
            // BGRA match the per-frame drawable wrap so the blit needs no flip.
            retainedSurface = SkSurfaces::RenderTarget(
                hwContext.get(),
                skgpu::Budgeted::kYes,
                SkImageInfo::Make(physicalWidth, physicalHeight,
                                  kBGRA_8888_SkColorType, kPremul_SkAlphaType, srgb),
                0,
                GrSurfaceOrigin::kTopLeft_GrSurfaceOrigin,
                nullptr);
        }
#else
        retainedSurface = surface->makeSurface(physicalWidth, physicalHeight);
#endif
        peer->makeCurrent(peer->engine, nullptr);
        KFloat matrix[] = { scale, 0,     0,
                            0,     scale, 0,
                            0,     0,     1 };
        scaleMatrix = graphicsMatrix(matrix);
    }

    void abandon() {
        lock();
        peer->makeCurrent(peer->engine, frame);

        if (surface) surface.reset();
        if (retainedSurface) retainedSurface.reset();
        capturedPng.reset();
        capturedJpeg.reset();
        if (renderTarget) {
            delete renderTarget;
            renderTarget = nullptr;
        }
        if (hwContext) {
            hwContext->releaseResourcesAndAbandonContext();
            hwContext.reset();
        }
        canvas = nullptr;

        peer->makeCurrent(peer->engine, nullptr);
        unlock();
    }
};

template <class T>
class DrawJobWorker;

#ifdef KOALA_NAPI
template <>
class DrawJobWorker<Napi::Function> : public Napi::AsyncWorker {
public:
    DrawJobWorker(Napi::Function &callback) : Napi::AsyncWorker(callback) {}

    void OnOK() override {
        Napi::HandleScope scope(Env());
        Callback().Call({Napi::Boolean::New(Env(), true)});
    }
};
#endif  // KOALA_NAPI

#ifdef KOALA_USE_JSC_VM

struct CompleterType {
    JSGlobalContextRef context;
    JSObjectRef callback;
    JSObjectRef function;
    CompleterType(
        JSContextRef context,
        JSObjectRef callback,
        JSObjectRef function
    ) : callback(callback), function(function) {
        this->context = JSGlobalContextRetain(JSContextGetGlobalContext(context));
        JSValueProtect(context, callback);
        JSValueProtect(context, function);
    }

    ~CompleterType() {
        JSValueUnprotect(context, callback);
        JSValueUnprotect(context, function);
        JSGlobalContextRelease(context);
    }
};

template <>
class DrawJobWorker<CompleterType*> {
public:
    CompleterType* completer;
    DrawJobWorker(CompleterType* completer) : completer(completer) {}

    virtual ~DrawJobWorker() {
        delete completer;
    }

    void OnOK() {
        JSValueRef exc {};
        JSValueRef arg = JSValueMakeBoolean(completer->context, true);
        auto result = JSObjectCallAsFunction(completer->context, completer->callback, completer->function, 1, &arg, &exc);
        (void)result;
    }

    void Queue() {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            Execute();
            dispatch_sync( dispatch_get_main_queue(), ^{
                OnOK();
                delete this;
            });
    });
    }

    virtual void Execute() = 0;
};
#endif // USE_JSC

template <class T>
class DrawJob : public DrawJobWorker<T> {
public:
    DrawJob(T completer, RedrawerData* data, SkPicture* picture, bool fullRedraw, KInt* damage)
        : DrawJobWorker<T>(completer), data(sk_ref_sp(data)), picture(sk_sp(picture)),
          fullRedraw(fullRedraw) {
        // `damage` is a flattened `sequence<IRect>`: damage[0] = count, then
        // 4 ints (left, top, right, bottom) per rect. Copied here synchronously so
        // the caller's ValueArray may be released immediately after the call.
        if (damage != nullptr) {
            KInt count = damage[0];
            damageRects.reserve(count);
            for (KInt i = 0; i < count; i++) {
                KInt off = 1 + i * 4;
                damageRects.emplace_back(SkIRect::MakeLTRB(
                    damage[off], damage[off + 1], damage[off + 2], damage[off + 3]));
            }
        }
    }

    void Execute() override {
        if (DrawJobWorker<T>::lock) data->lock();
        data->peer->makeCurrent(data->peer->engine, data->frame);
#ifdef SKOALA_USE_METAL
        GrBackendRenderTarget* makeMetalRenderTarget(RedrawerPeerBase*, int, int);
        std::unique_ptr<GrBackendRenderTarget> renderTarget(makeMetalRenderTarget(
            data->peer, data->physicalWidth, data->physicalHeight));
        sk_sp<SkSurface> surface = SkSurfaces::WrapBackendRenderTarget(
            data->hwContext.get(),
            *renderTarget,
            GrSurfaceOrigin::kTopLeft_GrSurfaceOrigin,
            SkColorType::kBGRA_8888_SkColorType,
            data->srgb,
            /* surfaceProps */ nullptr,
            /* RenderTargetReleaseProc */ nullptr,
            /* ReleaseContext */ nullptr
        );
        SkCanvas* canvas = surface->getCanvas();
#else
        sk_sp<GrDirectContext> hwContext = data->hwContext;
        SkCanvas* canvas = data->canvas;
#endif
        if (canvas) {
#if defined(SK_BUILD_FOR_OHOS)
            auto engine = reinterpret_cast<Engine*>(data->peer->engine);
            SkColor clearColor = engine ? engine->clearColor : 0x00000000;
#else
            SkColor clearColor = 0x00000000;
#endif
            SkCanvas* retainedCanvas = data->retainedSurface ? data->retainedSurface->getCanvas() : nullptr;
            if (retainedCanvas) {
                if (fullRedraw || damageRects.empty()) {
                    // Full frame: clear the retained surface and record everything.
                    retainedCanvas->clear(clearColor);
                    retainedCanvas->drawPicture(picture, data->scaleMatrix.get(), nullptr);
                } else {
                    // Partial: first clear the damaged regions — content may have moved
                    // out of a region, leaving stale pixels that the culled replay below
                    // won't overwrite. Then replay the culled picture once (its own clips
                    // restrict the actual drawing to those same regions).
                    for (const SkIRect& r : damageRects) {
                        retainedCanvas->save();
                        retainedCanvas->clipRect(SkRect::Make(r));
                        retainedCanvas->clear(clearColor);
                        retainedCanvas->restore();
                    }
                    retainedCanvas->drawPicture(picture, data->scaleMatrix.get(), nullptr);
                }
                // Blit the retained surface into the backbuffer (GPU→GPU on hardware,
                // raster→raster in headless).
                canvas->clear(clearColor);
                sk_sp<SkImage> retainedImage = data->retainedSurface->makeImageSnapshot();
                canvas->drawImage(retainedImage, 0.0f, 0.0f);
            } else {
                // No retained surface — fall back to a direct full-frame draw.
                canvas->clear(clearColor);
                canvas->drawPicture(picture, data->scaleMatrix.get(), nullptr);
            }
            if (data->hwContext) {
                data->hwContext->flush(GrFlushInfo());
            }
#ifdef SKOALA_USE_METAL
            surface->recordingContext()->asDirectContext()->flushAndSubmit();
#endif
            picture.reset();
            data->peer->swapBuffers(data->peer->engine, data->frame);
        }
        data->peer->makeCurrent(data->peer->engine, nullptr);
        if (DrawJobWorker<T>::lock) data->unlock();
    }

private:
    sk_sp<RedrawerData> data;
    sk_sp<SkPicture> picture;
    bool fullRedraw;
    std::vector<SkIRect> damageRects;
};

// On-demand readback of the retained surface for FrameData captures. Runs on
// the drawing worker with the same lock/makeCurrent discipline as DrawJob,
// so GL context handling is identical to the draw path. Nothing is retained
// per frame: a held GPU snapshot is copy-on-write and would force a texture
// copy on every subsequent draw — the surface is read only when a capture is
// requested. Encoded PNG+JPEG land in RedrawerData::captured{Png,Jpeg};
// the ArkTS side takes them with Graphics_TakeCapturedData once the promise
// resolves (OnOK), same boolean-free completion the draw jobs use.
class CaptureJob : public DrawJobWorker<KVMDeferred> {
public:
    CaptureJob(KVMDeferred deferred, sk_sp<RedrawerData> data)
        : DrawJobWorker<KVMDeferred>(deferred), data(std::move(data)) {}

    void Execute() override {
        RedrawerData* d = data.get();
        if (!d->retainedSurface) return;
        d->lock();
        d->peer->makeCurrent(d->peer->engine, d->frame);
        // Read the assembled frame from the retained surface with a direct
        // synchronous readPixels (the same mechanism the draw-time probe
        // used): the lazy snapshot->makeRasterImage() path never materialized
        // on this backend, while readPixels forces the flush and returns
        // real pixels. Surface coordinates are top-left — no flip needed.
        SkImageInfo info = SkImageInfo::Make(
            d->physicalWidth, d->physicalHeight,
            kRGBA_8888_SkColorType, kUnpremul_SkAlphaType);
        SkBitmap bitmap;
        bool havePixels = false;
        if (bitmap.tryAllocPixels(info)) {
            havePixels = d->retainedSurface->readPixels(
                info, bitmap.getPixels(), bitmap.rowBytes(), 0, 0);
        }
        d->peer->makeCurrent(d->peer->engine, nullptr);
        d->unlock();
        if (!havePixels) return;
        bitmap.setImmutable();
        SkPixmap src;
        if (!bitmap.peekPixels(&src)) return;

        // Encoding is pure CPU — done outside the lock.
        SkDynamicMemoryWStream pngBuf;
        if (SkPngEncoder::Encode(&pngBuf, src, {})) d->capturedPng = pngBuf.detachAsData();
        SkDynamicMemoryWStream jpegBuf;
        SkJpegEncoder::Options opts;
        opts.fQuality = 80;
        if (SkJpegEncoder::Encode(&jpegBuf, src, opts)) d->capturedJpeg = jpegBuf.detachAsData();
    }

    // EXPERIMENTAL: run inline on the caller's thread instead of the drawing
    // worker. This app presents via the synchronous draw path, so the
    // GrDirectContext has main-thread affinity; a worker-thread snapshot
    // reads back blank (GrDirectContext is not thread-safe). Hides the base
    // Queue() (non-virtual — static dispatch from platform-api).
    void Queue() {
        Execute();
        OnOK();
        delete this;
    }

private:
    sk_sp<RedrawerData> data;
};

template <class T>
inline void performDrawOperationAsync(T completer, RedrawerData* data, SkPicture* picture,
                                      bool fullRedraw, KInt* damage) {
    auto* job = new DrawJob<T>(completer, data, picture, fullRedraw, damage);
    job->Queue();
}

inline void performDrawOperationSync(RedrawerData* data, SkPicture* picture,
                                     bool fullRedraw, KInt* damage) {
    DrawJob<int> job(0, data, picture, fullRedraw, damage);
    job.Execute();
}

