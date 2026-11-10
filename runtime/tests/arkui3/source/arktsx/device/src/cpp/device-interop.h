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

#ifndef DEVICE_INTEROP_H
#define DEVICE_INTEROP_H

#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <cmath>
#include <string>
#include <mutex>
#include <atomic>

#include "koala-types.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "callback-resource.h"

// Register classpath for DeviceNativeModule
KOALA_ANI_INTEROP_MODULE_CLASSPATH(DeviceNativeModule, "arktsx.device.generated.framework.DeviceNativeModule")

// ---- Platform detection helpers ----

#ifdef KOALA_OHOS
#define DEVICE_PLATFORM "ohos"
#elif defined(KOALA_ANDROID)
#define DEVICE_PLATFORM "android"
#elif defined(KOALA_LINUX)
#define DEVICE_PLATFORM "linux"
#elif defined(KOALA_MACOS)
#define DEVICE_PLATFORM "macos"
#elif defined(KOALA_WINDOWS)
#define DEVICE_PLATFORM "windows"
#else
#define DEVICE_PLATFORM "unknown"
#endif

// ---- Platform-specific includes ----

#if defined(KOALA_OHOS)
// OHOS NDK headers. All are optional at compile time (SDK-version dependent)
// and every use site is gated on the corresponding HAS_* macro.
#if __has_include(<deviceinfo.h>)
#include <deviceinfo.h>
#define HAS_OHOS_DEVICEINFO 1
#endif
#if __has_include(<LocationKit/oh_location.h>)
#include <LocationKit/oh_location.h>
#define HAS_OHOS_LOCATION 1
#endif
#if __has_include(<accesstoken/ability_access_control.h>)
#include <accesstoken/ability_access_control.h>
#define HAS_OHOS_ACCESS_TOKEN 1
#endif
#if __has_include(<sensors/oh_sensor.h>)
#include <sensors/oh_sensor.h>
#define HAS_OHOS_SENSOR 1
#endif
#include <sys/utsname.h>
#elif defined(KOALA_ANDROID)
#include <sys/system_properties.h>
#include <sys/utsname.h>
#elif defined(KOALA_LINUX) || defined(KOALA_MACOS)
#include <sys/utsname.h>
#endif

// ---- API kind for device module ----
static const int DEVICE_API_KIND = 20;

// ---- Unified device result codes ----
//
// Hardware absence, disabled switches and denied permissions are *states*,
// not exceptions (Agentic Toolbox Roadmap, @arktsx/device). Native impls map
// platform codes onto these; getLastErrorCode() returns them and
// getLastErrorText() carries the raw platform code for diagnostics.

enum DeviceResult {
    DEVICE_OK = 0,
    /** Capability has no implementation on this platform. */
    DEVICE_ERROR_UNSUPPORTED = 1,
    /** Hardware/service exists but is switched off. */
    DEVICE_ERROR_DISABLED = 2,
    /** App lacks the runtime permission. */
    DEVICE_ERROR_PERMISSION_DENIED = 3,
    /** Caller passed an out-of-range parameter. */
    DEVICE_ERROR_INVALID_PARAM = 4,
    /** Operation requires an active session (start first). */
    DEVICE_ERROR_NOT_ACTIVE = 5,
    /** Platform service failed / is unavailable. */
    DEVICE_ERROR_SERVICE_UNAVAILABLE = 6,
    /** Platform-specific failure; see error text for the raw code. */
    DEVICE_ERROR_PLATFORM = 7,
};

// True when the simulated device backend is enabled. Desktop tests and qa
// fixtures set ARKTSX_DEVICE_SIMULATE=1 to get deterministic location
// tracks and virtual NFC tags without hardware.
inline bool deviceSimulationEnabled() {
    const char* v = getenv("ARKTSX_DEVICE_SIMULATE");
    if (!v || !*v) return false;
    return strcmp(v, "0") != 0 && strcmp(v, "false") != 0 && strcmp(v, "FALSE") != 0;
}

#endif // DEVICE_INTEROP_H
