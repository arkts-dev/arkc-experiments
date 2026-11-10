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

#include "device-interop.h"

#include <string>
#include <unistd.h>

#if defined(KOALA_ANDROID)
#include "android/DeviceJni.h"
#endif

// ---- Helpers ----

static KStringPtr makeString(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

// ---- Finalizer ----

KNativePointer impl_DeviceInfo_GetFinalizer() {
    return nullptr;  // All-static class, no instance cleanup needed
}
KOALA_INTEROP_0(DeviceInfo_GetFinalizer, KNativePointer)

// ---- getModel ----

KStringPtr impl_DeviceInfo_GetModel() {
#if defined(KOALA_OHOS) && HAS_OHOS_DEVICEINFO
    const char* model = OH_GetProductModel();
    return makeString(model && *model ? model : "Unknown");
#elif defined(KOALA_ANDROID)
    char model[PROP_VALUE_MAX] = {0};
    __system_property_get("ro.product.model", model);
    return makeString(model[0] ? model : "Unknown");
#elif defined(KOALA_LINUX)
    FILE* f = fopen("/sys/class/dmi/id/product_name", "r");
    if (f) {
        char buf[256] = {0};
        size_t n = fread(buf, 1, sizeof(buf) - 1, f);
        fclose(f);
        if (n > 0) {
            while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r'))
                buf[--n] = '\0';
            if (n > 0) return makeString(buf);
        }
    }
    return makeString("Desktop");
#else
    return makeString("Unknown");
#endif
}
KOALA_INTEROP_0(DeviceInfo_GetModel, KStringPtr)

// ---- getManufacturer ----

KStringPtr impl_DeviceInfo_GetManufacturer() {
#if defined(KOALA_OHOS) && HAS_OHOS_DEVICEINFO
    const char* manufacture = OH_GetManufacture();
    return makeString(manufacture && *manufacture ? manufacture : "Unknown");
#elif defined(KOALA_ANDROID)
    char mfr[PROP_VALUE_MAX] = {0};
    __system_property_get("ro.product.manufacturer", mfr);
    return makeString(mfr[0] ? mfr : "Unknown");
#elif defined(KOALA_LINUX)
    FILE* f = fopen("/sys/class/dmi/id/sys_vendor", "r");
    if (f) {
        char buf[256] = {0};
        size_t n = fread(buf, 1, sizeof(buf) - 1, f);
        fclose(f);
        if (n > 0) {
            while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r'))
                buf[--n] = '\0';
            if (n > 0) return makeString(buf);
        }
    }
    return makeString("Unknown");
#else
    return makeString("Unknown");
#endif
}
KOALA_INTEROP_0(DeviceInfo_GetManufacturer, KStringPtr)

// ---- getOsVersion ----

KStringPtr impl_DeviceInfo_GetOsVersion() {
#if defined(KOALA_OHOS) && HAS_OHOS_DEVICEINFO
    const char* version = OH_GetOSFullName();
    return makeString(version && *version ? version : "0");
#elif defined(KOALA_ANDROID)
    char ver[PROP_VALUE_MAX] = {0};
    __system_property_get("ro.build.version.release", ver);
    return makeString(ver[0] ? ver : "0");
#elif defined(KOALA_LINUX) || defined(KOALA_MACOS)
    struct utsname info;
    if (uname(&info) == 0) {
        return makeString(info.release);
    }
    return makeString("0");
#else
    return makeString("0");
#endif
}
KOALA_INTEROP_0(DeviceInfo_GetOsVersion, KStringPtr)

// ---- getSdkVersion ----

KInt impl_DeviceInfo_GetSdkVersion() {
#if defined(KOALA_OHOS) && HAS_OHOS_DEVICEINFO
    return OH_GetSdkApiVersion();
#elif defined(KOALA_ANDROID)
    char sdk[PROP_VALUE_MAX] = {0};
    __system_property_get("ro.build.version.sdk", sdk);
    return sdk[0] ? atoi(sdk) : 0;
#else
    return 0;
#endif
}
KOALA_INTEROP_0(DeviceInfo_GetSdkVersion, KInt)

// ---- getPlatform ----

KStringPtr impl_DeviceInfo_GetPlatform() {
    return makeString(DEVICE_PLATFORM);
}
KOALA_INTEROP_0(DeviceInfo_GetPlatform, KStringPtr)

// ---- isTablet ----

KBoolean impl_DeviceInfo_IsTablet() {
#if defined(KOALA_OHOS) && HAS_OHOS_DEVICEINFO
    const char* deviceType = OH_GetDeviceType();
    return deviceType && strcmp(deviceType, "tablet") == 0 ? 1 : 0;
#elif defined(KOALA_ANDROID)
    char chars[PROP_VALUE_MAX] = {0};
    __system_property_get("ro.build.characteristics", chars);
    return strstr(chars, "tablet") != nullptr ? 1 : 0;
#else
    return false;
#endif
}
KOALA_INTEROP_0(DeviceInfo_IsTablet, KBoolean)

// ---- isFoldable ----

KBoolean impl_DeviceInfo_IsFoldable() {
#if defined(KOALA_ANDROID)
    // Canonical foldable indicator: the hinge-angle sensor feature
    // (FEATURE_SENSOR_HINGE_ANGLE, API 30+). Routed through DeviceBridge
    // so PackageManager is reached with the app's own context.
    return devicejni::isFoldable();
#else
    // OHOS: fold posture is a managed @ohos.display API — Path 2 future
    // work; the NDK exposes no form-factor query. Desktop: never.
    return false;
#endif
}
KOALA_INTEROP_0(DeviceInfo_IsFoldable, KBoolean)

// ---- setForeignContext ----

void impl_DeviceInfo_SetForeignContext(KNativePointer environment, KNativePointer appContext) {
#if defined(KOALA_ANDROID)
    // environment is the JavaVM*, appContext a global-ref'd Activity — the
    // same ForeignContext the app shell hands to the ArkTS entry point.
    devicejni::setForeignContext(reinterpret_cast<void*>(environment),
                                  reinterpret_cast<void*>(appContext));
#else
    (void)environment;
    (void)appContext;
#endif
}
KOALA_INTEROP_DIRECT_V2(DeviceInfo_SetForeignContext, KNativePointer, KNativePointer)

// ---- Device-level commands and environment ----
//
// Platform support is a state, never an exception: every command returns a
// DeviceResult code and every getter an unknown/empty sentinel where the
// platform bridge does not exist (see each comment).

#include <clocale>
#include <ctime>

#if defined(KOALA_OHOS)
#include "window_manager/oh_window.h"
#define HAS_OHOS_WINDOW_MANAGER 1
#else
#define HAS_OHOS_WINDOW_MANAGER 0
#endif

// ---- getClipboardText / setClipboardText ----
//
// OHOS: the pasteboard C-API is UDMF-record based; bridging plain text
// through it is pending, so OHOS reports UNSUPPORTED / "" for now.
// Android: ClipboardManager via DeviceBridge. Desktop sim: process-local.

#if defined(KOALA_LINUX) || defined(KOALA_MACOS) || defined(KOALA_WINDOWS)
static std::string g_simClipboard;
#endif

KStringPtr impl_DeviceInfo_GetClipboardText() {
#if defined(KOALA_OHOS)
    return makeString("");
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return makeString("");
    return makeString(devicejni::getClipboardText());
#else
    return makeString(g_simClipboard);
#endif
}
KOALA_INTEROP_0(DeviceInfo_GetClipboardText, KStringPtr)

KInt impl_DeviceInfo_SetClipboardText(const KStringPtr& text) {
    const std::string value = text.isNull() ? std::string() : std::string(text.c_str(), text.length());
#if defined(KOALA_OHOS)
    return DEVICE_ERROR_UNSUPPORTED; // pasteboard UDMF bridge pending
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    return devicejni::setClipboardText(value.c_str()) ? DEVICE_OK : DEVICE_ERROR_PLATFORM;
#else
    g_simClipboard = value;
    return DEVICE_OK;
#endif
}
KOALA_INTEROP_1(DeviceInfo_SetClipboardText, KInt, KStringPtr)

// ---- getLocale / getTimeZone ----
//
// Both are best-effort from the C runtime environment (portable across all
// three platforms): setlocale() for the locale, the TZ variable or the
// /etc/localtime symlink target for the IANA zone id.

KStringPtr impl_DeviceInfo_GetLocale() {
    const char* locale = std::setlocale(LC_ALL, "");
    if (locale == nullptr || locale[0] == '\0') return makeString("unknown");
    // "en_US.UTF-8" -> "en-US"; tolerate already-dashed forms.
    std::string value(locale);
    const auto dot = value.find('.');
    if (dot != std::string::npos) value = value.substr(0, dot);
    const auto underscore = value.find('_');
    if (underscore != std::string::npos) value[underscore] = '-';
    return makeString(value);
}
KOALA_INTEROP_0(DeviceInfo_GetLocale, KStringPtr)

KStringPtr impl_DeviceInfo_GetTimeZone() {
    if (const char* tz = std::getenv("TZ"); tz != nullptr && tz[0] != '\0' && std::strchr(tz, '/') != nullptr) {
        // TZ set to an explicit IANA name (":Europe/Moscow" or "Europe/Moscow")
        return makeString(tz[0] == ':' ? tz + 1 : tz);
    }
    // No TZ: resolve through the zoneinfo symlink the platform maintains.
    // Windows has no /etc/localtime; it falls through to "unknown" unless TZ
    // is set explicitly above.
#if !defined(KOALA_WINDOWS)
    char buffer[512] = {0};
    const ssize_t length = readlink("/etc/localtime", buffer, sizeof(buffer) - 1);
    if (length > 0) {
        buffer[length] = '\0';
        std::string value(buffer);
        const auto zoneinfo = value.find("zoneinfo/");
        if (zoneinfo != std::string::npos) return makeString(value.substr(zoneinfo + 9));
    }
#endif
    return makeString("unknown");
}
KOALA_INTEROP_0(DeviceInfo_GetTimeZone, KStringPtr)

// ---- keepScreenOn ----
//
// OHOS: OH_WindowManager_SetWindowKeepScreenOn (window_manager C-API).
// Android: window flag via DeviceBridge. Desktop: UNSUPPORTED.

KInt impl_DeviceInfo_KeepScreenOn(KInt windowId, KBoolean enabled) {
#if defined(KOALA_OHOS) && HAS_OHOS_WINDOW_MANAGER
    const int32_t rc = OH_WindowManager_SetWindowKeepScreenOn(static_cast<int32_t>(windowId),
                                                              enabled != 0);
    if (rc != 0) return DEVICE_ERROR_PLATFORM;
    return DEVICE_OK;
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    return devicejni::keepScreenOn(enabled != 0) ? DEVICE_OK : DEVICE_ERROR_PLATFORM;
#else
    (void)windowId;
    (void)enabled;
    return DEVICE_ERROR_UNSUPPORTED;
#endif
}
KOALA_INTEROP_DIRECT_2(DeviceInfo_KeepScreenOn, KInt, KInt, KBoolean)

// ---- setTorch ----
//
// OHOS: no lamp C-API — UNSUPPORTED as a state. Android: CameraManager
// torch mode. Desktop sim: accepted no-op so UI flows are testable.

KInt impl_DeviceInfo_SetTorch(KBoolean enabled) {
#if defined(KOALA_OHOS)
    (void)enabled;
    return DEVICE_ERROR_UNSUPPORTED;
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    return devicejni::setTorch(enabled != 0) ? DEVICE_OK : DEVICE_ERROR_PLATFORM;
#else
    (void)enabled;
    return DEVICE_OK;
#endif
}
KOALA_INTEROP_DIRECT_1(DeviceInfo_SetTorch, KInt, KBoolean)

// ---- openPermissionSettings ----
//
// Android: app details settings intent from the activity. OHOS: needs an
// ability-start bridge through the app shell — UNSUPPORTED as a state.

KInt impl_DeviceInfo_OpenPermissionSettings() {
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    return devicejni::openPermissionSettings() ? DEVICE_OK : DEVICE_ERROR_PLATFORM;
#else
    return DEVICE_ERROR_UNSUPPORTED;
#endif
}
KOALA_INTEROP_0(DeviceInfo_OpenPermissionSettings, KInt)
