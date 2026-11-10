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

// Android JNI bridge for @arktsx/device (location + NFC reader mode +
// SensorManager).
//
// Java side: com.arkui3.core.DeviceBridge (framework Android shell) owns the
// platform objects (LocationManager, NfcAdapter, SensorManager) and calls
// back through its external nativeOnLocation/nativeOnTag/nativeOnSensor
// methods. We bind those with
// RegisterNatives from *this* library — not by relying on lazy JNI symbol
// resolution — so events always land in the same library instance the ArkTS
// interop layer talks to, regardless of how many copies of the .so the
// process has mapped.
//
// Seeding: DeviceInfo.setForeignContext(environment, appContext) receives the
// ForeignContext provided by the app shell (JavaVM* + Activity global ref),
// mirroring the haptics module.

#ifndef DEVICE_ANDROID_JNI_H
#define DEVICE_ANDROID_JNI_H

#include <string>
#include <cstdint>

namespace devicejni {

// Event entry points defined by the owning .cc files (teardown-barrier
// re-validation happens there, next to the state they protect).
void devicejni_onBatteryChanged();
void devicejni_onConnectivityChanged();

// Called from impl_DeviceInfo_SetForeignContext. `environment` is a JavaVM*,
// `appContext` a global-ref'd Activity (nullptr on other platforms).
void setForeignContext(void* environment, void* appContext);

// True when the ForeignContext has been seeded (VM + Activity available).
bool available();

// True when the device advertises the hinge-angle sensor feature — the
// canonical foldable indicator (DeviceBridge.isFoldable).
bool isFoldable();

// ---- Location (backed by android.location.LocationManager) ----

/** 1 enabled, 0 disabled, -1 unknown (no context). */
int isLocationEnabled();
/** 2 = ACCESS_FINE_LOCATION, 1 = ACCESS_COARSE_LOCATION, 0 = none, -1 unknown. */
int checkLocationPermission();
/** Register listeners; false when context/permission/providers are missing.
 * `useScene` is the LocationUseScene value (0 daily, 1 navigation, 2 sport,
 * 3 transport) — the bridge maps it to a provider set so low-power scenes do
 * not engage full-rate GNSS polling. */
bool startLocationUpdates(int intervalSec, int useScene);
void stopLocationUpdates();

// ---- NFC (backed by android.nfc.NfcAdapter reader mode) ----

/** 1 hardware present, 0 absent, -1 unknown. */
int isNfcSupported();
/** 1 radio on, 0 off, -1 unknown. */
int isNfcEnabled();
/** Enter reader mode; false when unsupported/disabled/no Activity. */
bool startTagReading();
void stopTagReading();

// ---- Sensors (backed by android.hardware.SensorManager) ----
// Type codes crossing this boundary are OURS (Sensor.cc's SensorTypeId /
// lib/sensors.ets SensorType), never Android TYPE_* constants; the mapping
// lives in DeviceBridge.kt next to the SensorManager calls.

int getSensorCount();
std::string getSensorName(int index);
/** Our SensorType code for the sensor at index (255 = OTHER). */
int getSensorType(int index);
/** Raw Android TYPE_* code for the sensor at index, informational. */
int getSensorPlatformType(int index);
std::string getSensorVendor(int index);
double getSensorResolution(int index);
/** Slowest supported rate in Hz; 0 when unknown. */
double getSensorMinRateHz(int index);
/** Fastest supported rate in Hz; 0 when unknown. */
double getSensorMaxRateHz(int index);
/** 1 when a sensor of our type exists, 0 absent, -1 unknown. */
int isSensorAvailable(int ourType);
/** Register a listener for our type at rateHz; false when unavailable. */
bool startSensor(int ourType, int rateHz);
void stopSensor(int ourType);

// ---- Event delivery targets (installed by Location.cc / Nfc.cc / Sensor.cc) ----

using LocationCallback = void (*)(double latitude, double longitude, double altitude,
                                  double accuracy, double speed, double direction,
                                  int64_t timeForFix);
void setLocationCallback(LocationCallback callback);

using TagCallback = void (*)(const char* technologies, const char* tagId,
                             int hasNdef, const char* ndefText);
void setTagCallback(TagCallback callback);

using SensorCallback = void (*)(int ourType, const double* values, int count,
                                int64_t timestampNs, int accuracy);
void setSensorCallback(SensorCallback callback);

// ---- Device-level commands (see DeviceInfo.idl) ----

/** System clipboard text, "" on failure. */
std::string getClipboardText();
bool setClipboardText(const char* text);
bool keepScreenOn(bool enabled);
bool setTorch(bool enabled);
bool openPermissionSettings();

// ---- Connectivity (ConnectivityManager; events -> nativeOnConnectivityChanged) ----

/** 0 none, 1 wifi, 2 cellular, 3 ethernet, 4 unknown. */
int getConnectivityType();
/** 1/0 metered, -1 unknown. */
int isConnectivityMetered();
bool startConnectivityWatch();
void stopConnectivityWatch();

// ---- Battery (sticky intent + broadcast; events -> nativeOnBatteryChanged) ----

/** 0..100, -1 unknown. */
int getBatteryLevel();
/** 1/0 charging, -1 unknown. */
int isBatteryCharging();
/** 0 none, 1 wired, 2 wireless, 3 unknown. */
int getBatteryChargingType();
/** 1/0 power-saver, -1 unknown. */
int isPowerSaver();
bool startBatteryWatch();
void stopBatteryWatch();

// ---- SecureStore (AndroidKeyStore AES-GCM; hex(nonce[12] || body)) ----

bool secureStoreGenerate(const char* alias);
bool secureStoreHas(const char* alias);
void secureStoreDelete(const char* alias);
/** Hex ciphertext or nullptr on failure. */
const char* secureStoreEncrypt(const char* alias, const char* plain);
/** Plaintext or nullptr on failure (wrong key, tampered input). */
const char* secureStoreDecrypt(const char* alias, const char* cipherHex);

} // namespace devicejni

#endif // DEVICE_ANDROID_JNI_H
