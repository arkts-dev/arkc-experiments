/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

/**
 * showcase_c_api.cc — the external library's C API.
 *
 * Each function is an extern "C" entry point called directly by the generated
 * impl_* wrappers in direct binding mode.  There is no intermediate capi_*
 * adapter layer: the generator declares these symbols in the generated .gen.h
 * and calls them from the generated .gen.cc.
 *
 * The functions receive and return Pod types (Vec2_Pod, Rect_Pod, etc.) from
 * dataclass-layout.gen.h, which are layout-compatible with the external
 * library's C++ value types, so the conversions are trivial reinterpretations
 * that compile away in release mode.
 *
 * [NativeCustom] methods (echoNested, all ShowcaseArrayApi methods) are absent
 * here — those are implemented in demo_native_overrides.cc because they
 * require C++ idioms (std::vector<T>, custom ABI decode/encode) that cannot
 * be generated and are genuinely user-provided.
 */

#include "demo_lib.h"
#include "generated/ShowcaseApi.gen.h"
#include "generated/ShowcaseArrayApi.gen.h"
#include "showcase_lib.h"

// ─────────────────────────────────────────────────────────────────────────────
// Layout-compatible type conversion.
//
// Pod types from the generated headers and showcase:: types from the external
// library are structurally identical: same member order, same primitive widths.
// We reinterpret the bits without UB using a union.
// ─────────────────────────────────────────────────────────────────────────────

template<typename To, typename From>
static inline To pod_cast(const From& from)
{
    static_assert(sizeof(To) == sizeof(From), "pod_cast: size mismatch");
    union { From from; To to; } u = { from };
    return u.to;
}

// ─────────────────────────────────────────────────────────────────────────────
// Finalizers
// ─────────────────────────────────────────────────────────────────────────────

extern "C" KNativePointer ShowcaseApi_GetFinalizer()
{
    return fnPtr(noop_finalizer);
}

extern "C" KNativePointer ShowcaseArrayApi_GetFinalizer()
{
    return fnPtr(noop_finalizer);
}

// ─────────────────────────────────────────────────────────────────────────────
// ShowcaseApi — C API implementations
// ─────────────────────────────────────────────────────────────────────────────

extern "C" Vec2_Pod ShowcaseApi_EchoVec2(KNativePointer, Vec2_Pod v)
{
    return pod_cast<Vec2_Pod>(showcase::echo_vec2(pod_cast<showcase::Vec2>(v)));
}

extern "C" Vec2_Pod ShowcaseApi_AddVec2(KNativePointer, Vec2_Pod a, Vec2_Pod b)
{
    return pod_cast<Vec2_Pod>(showcase::add_vec2(pod_cast<showcase::Vec2>(a),
                                                  pod_cast<showcase::Vec2>(b)));
}

extern "C" Vec2_Pod ShowcaseApi_TransformPoint(KNativePointer, Transform2D_Pod t, Vec2_Pod p)
{
    return pod_cast<Vec2_Pod>(
        showcase::transform_point(pod_cast<showcase::Transform2D>(t),
                                   pod_cast<showcase::Vec2>(p)));
}

extern "C" void ShowcaseApi_UnpackRect(KNativePointer, Rect_Pod r,
                                        KFloat* left, KFloat* top,
                                        KFloat* right, KFloat* bottom)
{
    showcase::unpack_rect(pod_cast<showcase::Rect>(r), left, top, right, bottom);
}

extern "C" Timestamp_Pod ShowcaseApi_GetTimestamp(KNativePointer)
{
    return pod_cast<Timestamp_Pod>(showcase::get_timestamp());
}

extern "C" Color4f_Pod ShowcaseApi_ColorToVec4(KNativePointer, Color_Pod c)
{
    return pod_cast<Color4f_Pod>(showcase::color_to_vec4(pod_cast<showcase::Color>(c)));
}

extern "C" Vec2_Pod ShowcaseApi_Lerp(KNativePointer, Vec2_Pod a, Vec2_Pod b, KFloat t)
{
    return pod_cast<Vec2_Pod>(showcase::lerp_vec2(pod_cast<showcase::Vec2>(a),
                                                   pod_cast<showcase::Vec2>(b), t));
}

extern "C" GpuHandle_Pod ShowcaseApi_GetGpuHandle(KNativePointer)
{
    return pod_cast<GpuHandle_Pod>(showcase::get_gpu_handle());
}

extern "C" Rect_Pod ShowcaseApi_ClampRect(KNativePointer, Rect_Pod r, Rect_Pod bounds)
{
    return pod_cast<Rect_Pod>(showcase::clamp_rect(pod_cast<showcase::Rect>(r),
                                                    pod_cast<showcase::Rect>(bounds)));
}

extern "C" KBoolean ShowcaseApi_RectContains(KNativePointer, Rect_Pod outer, Rect_Pod inner)
{
    return showcase::rect_contains(pod_cast<showcase::Rect>(outer),
                                    pod_cast<showcase::Rect>(inner)) ? 1 : 0;
}

extern "C" IRect_Pod ShowcaseApi_MakeIRect(KNativePointer, KInt l, KInt t, KInt r, KInt b)
{
    return pod_cast<IRect_Pod>(showcase::make_irect(l, t, r, b));
}

extern "C" Rect_Pod ShowcaseApi_IrectToRect(KNativePointer, IRect_Pod ir)
{
    return pod_cast<Rect_Pod>(showcase::irect_to_rect(pod_cast<showcase::IRect>(ir)));
}

extern "C" LogEvent_Pod ShowcaseApi_GetLogEvent(KNativePointer)
{
    return pod_cast<LogEvent_Pod>(showcase::get_log_event());
}

extern "C" void ShowcaseApi_SubmitLogEvent(KNativePointer, LogEvent_Pod ev)
{
    showcase::submit_log_event(pod_cast<showcase::LogEvent>(ev));
}

extern "C" AnimKeyframe_Pod ShowcaseApi_GetKeyframe(KNativePointer, KInt idx)
{
    return pod_cast<AnimKeyframe_Pod>(showcase::get_keyframe(idx));
}

extern "C" KBoolean ShowcaseApi_OptionalColor(KNativePointer, KBoolean present, KNativePointer returnBuffer)
{
    auto r = showcase::optional_color(present != 0);
    if (!r.present) return 0;
    *reinterpret_cast<Color4f_Pod*>(returnBuffer) = pod_cast<Color4f_Pod>(r.value);
    return 1;
}

extern "C" KBoolean ShowcaseApi_OptionalCount(KNativePointer, KBoolean present, KInt base, KInt* returnValueBuf)
{
    auto r = showcase::optional_count(present != 0, base);
    if (!r.present) return 0;
    *returnValueBuf = r.value;
    return 1;
}

extern "C" KBoolean ShowcaseApi_EchoOptionalColor(KNativePointer, KNativePointer color, KNativePointer returnBuffer)
{
    const auto* c = reinterpret_cast<const showcase::Color4f*>(color);
    auto r = showcase::echo_optional_color(c);
    if (!r.present) return 0;
    *reinterpret_cast<Color4f_Pod*>(returnBuffer) = pod_cast<Color4f_Pod>(r.value);
    return 1;
}

extern "C" Vec4_Pod ShowcaseApi_Vec3ToHomogeneous(KNativePointer, Vec3_Pod v, KFloat w)
{
    return pod_cast<Vec4_Pod>(showcase::vec3_to_homogeneous(pod_cast<showcase::Vec3>(v), w));
}

extern "C" Vec3_Pod ShowcaseApi_Vec4ToVec3(KNativePointer, Vec4_Pod v)
{
    return pod_cast<Vec3_Pod>(showcase::vec4_to_vec3(pod_cast<showcase::Vec4>(v)));
}
