/**
 *                   PRODUCED BY  | @license
 *   ___________________________  | Copyright (c) 2026 Huawei Device Co., Ltd.
 *  |   _____   ____     _      | | Licensed under the Apache License, Version 2.0 (the "License");
 *  |  |_   _| |  _ \   | |     | | you may not use this file except in compliance with the License.
 *  |    | |   | | \ \  | |     | | You may obtain a copy of the License at
 *  |    | |   | |  | | | |     | |
 *  |    | |   | |  | | | |     | | http://www.apache.org/licenses/LICENSE-2.0
 *  |   _| |_  | |__| | | |__   | |
 *  |  |_____| |______| |____|  | | Unless required by applicable law or agreed to in writing, software
 *  |                           | | distributed under the License is distributed on an "AS IS" BASIS,
 *  |    I     Z     E     R    | | WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *  |___________________________| | See the License for the specific language governing permissions and
 *                                | limitations under the License.
 *  Generator ........arktsx-gen  |
 *  Generator .............0.5.0  | WARNING! THIS FILE IS AUTO-GENERATED. DO NOT MAKE CHANGES.
 *  Generator ...............N/A  | THEY WILL BE LOST ON NEXT GENERATION!
 *                                |
 */

import { ani } from "arkruntime";
import { registerNativeModuleLibraryName, loadNativeModuleLibrary, pointer } from '@koalaui/interop'

export class DeviceNativeModule {
  static {
    registerNativeModuleLibraryName("InteropNativeModule", "DeviceNativeModule")
    loadNativeModuleLibrary("DeviceNativeModule")
  }
  @ani.unsafe.Direct
  static native _Battery_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _Battery_Create(): pointer
  @ani.unsafe.Direct
  static native _Battery_GetLevel(self: pointer): int
  @ani.unsafe.Direct
  static native _Battery_IsCharging(self: pointer): int
  @ani.unsafe.Direct
  static native _Battery_GetChargingType(self: pointer): int
  @ani.unsafe.Direct
  static native _Battery_IsPowerSaver(self: pointer): int
  @ani.unsafe.Direct
  static native _Battery_SupportsChangeEvents(self: pointer): int
  @ani.unsafe.Direct
  static native _Battery_StartWatching(self: pointer): int
  @ani.unsafe.Direct
  static native _Battery_StopWatching(self: pointer): int
  @ani.unsafe.Direct
  static native _Battery_IsWatching(self: pointer): int
  static native _Battery_WaitForChange(self: pointer): object
  @ani.unsafe.Direct
  static native _Battery_UnblockWaitForChange(self: pointer): void
  static native _Battery_GetLastErrorText(self: pointer): String
  @ani.unsafe.Direct
  static native _Biometric_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _Biometric_Create(): pointer
  @ani.unsafe.Direct
  static native _Biometric_IsSupported(self: pointer): int
  @ani.unsafe.Direct
  static native _Biometric_IsEnrolled(self: pointer): int
  static native _Biometric_Prompt(self: pointer, reason: String): int
  @ani.unsafe.Direct
  static native _Biometric_CancelPrompt(self: pointer): int
  @ani.unsafe.Direct
  static native _Biometric_IsPrompting(self: pointer): int
  @ani.unsafe.Direct
  static native _Biometric_GetLastOutcome(self: pointer): int
  static native _Biometric_WaitForPrompt(self: pointer): object
  @ani.unsafe.Direct
  static native _Biometric_UnblockWaitForPrompt(self: pointer): void
  static native _Biometric_GetLastErrorText(self: pointer): String
  @ani.unsafe.Direct
  static native _Biometric_SetSimOutcome(self: pointer, outcome: int): void
  @ani.unsafe.Direct
  static native _Connectivity_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _Connectivity_Create(): pointer
  @ani.unsafe.Direct
  static native _Connectivity_GetConnectionType(self: pointer): int
  @ani.unsafe.Direct
  static native _Connectivity_IsMetered(self: pointer): int
  @ani.unsafe.Direct
  static native _Connectivity_IsOnline(self: pointer): int
  @ani.unsafe.Direct
  static native _Connectivity_SupportsChangeEvents(self: pointer): int
  @ani.unsafe.Direct
  static native _Connectivity_StartWatching(self: pointer): int
  @ani.unsafe.Direct
  static native _Connectivity_StopWatching(self: pointer): int
  @ani.unsafe.Direct
  static native _Connectivity_IsWatching(self: pointer): int
  static native _Connectivity_WaitForChange(self: pointer): object
  @ani.unsafe.Direct
  static native _Connectivity_UnblockWaitForChange(self: pointer): void
  static native _Connectivity_GetLastErrorText(self: pointer): String
  @ani.unsafe.Direct
  static native _DeviceInfo_GetFinalizer(): pointer
  static native _DeviceInfo_GetModel(): String
  static native _DeviceInfo_GetManufacturer(): String
  static native _DeviceInfo_GetOsVersion(): String
  @ani.unsafe.Direct
  static native _DeviceInfo_GetSdkVersion(): int
  static native _DeviceInfo_GetPlatform(): String
  @ani.unsafe.Direct
  static native _DeviceInfo_IsTablet(): boolean
  @ani.unsafe.Direct
  static native _DeviceInfo_IsFoldable(): boolean
  @ani.unsafe.Direct
  static native _DeviceInfo_SetForeignContext(environment: pointer, appContext: pointer): void
  static native _DeviceInfo_GetClipboardText(): String
  static native _DeviceInfo_SetClipboardText(text: String): int
  static native _DeviceInfo_GetLocale(): String
  static native _DeviceInfo_GetTimeZone(): String
  @ani.unsafe.Direct
  static native _DeviceInfo_KeepScreenOn(windowId: int, enabled: boolean): int
  @ani.unsafe.Direct
  static native _DeviceInfo_SetTorch(enabled: boolean): int
  @ani.unsafe.Direct
  static native _DeviceInfo_OpenPermissionSettings(): int
  @ani.unsafe.Direct
  static native _Location_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _Location_Create(): pointer
  @ani.unsafe.Direct
  static native _Location_IsLocationEnabled(self: pointer): int
  @ani.unsafe.Direct
  static native _Location_CheckPermission(self: pointer): int
  @ani.unsafe.Direct
  static native _Location_StartLocationUpdates(self: pointer, intervalSec: int, useScene: int): int
  static native _Location_StopLocationUpdates(self: pointer): int
  @ani.unsafe.Direct
  static native _Location_IsUpdating(self: pointer): int
  static native _Location_WaitForLocation(self: pointer): object
  static native _Location_UnblockWaitForLocation(self: pointer): void
  @ani.unsafe.Direct
  static native _Location_GetLatitude(self: pointer): double
  @ani.unsafe.Direct
  static native _Location_GetLongitude(self: pointer): double
  @ani.unsafe.Direct
  static native _Location_GetAltitude(self: pointer): double
  @ani.unsafe.Direct
  static native _Location_GetAccuracy(self: pointer): double
  @ani.unsafe.Direct
  static native _Location_GetSpeed(self: pointer): double
  @ani.unsafe.Direct
  static native _Location_GetDirection(self: pointer): double
  @ani.unsafe.Direct
  static native _Location_GetTimeForFix(self: pointer): long
  @ani.unsafe.Direct
  static native _Location_GetSourceType(self: pointer): int
  @ani.unsafe.Direct
  static native _Location_GetLastErrorCode(self: pointer): int
  static native _Location_GetLastErrorText(self: pointer): String
  @ani.unsafe.Direct
  static native _Nfc_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _Nfc_Create(): pointer
  @ani.unsafe.Direct
  static native _Nfc_IsSupported(self: pointer): int
  @ani.unsafe.Direct
  static native _Nfc_IsEnabled(self: pointer): int
  @ani.unsafe.Direct
  static native _Nfc_StartTagReading(self: pointer): int
  static native _Nfc_StopTagReading(self: pointer): int
  @ani.unsafe.Direct
  static native _Nfc_IsReading(self: pointer): int
  static native _Nfc_WaitForTag(self: pointer): object
  static native _Nfc_UnblockWaitForTag(self: pointer): void
  static native _Nfc_GetTagTechnologies(self: pointer): String
  static native _Nfc_GetTagId(self: pointer): String
  @ani.unsafe.Direct
  static native _Nfc_HasNdef(self: pointer): int
  static native _Nfc_GetNdefText(self: pointer): String
  @ani.unsafe.Direct
  static native _Nfc_GetLastErrorCode(self: pointer): int
  static native _Nfc_GetLastErrorText(self: pointer): String
  @ani.unsafe.Direct
  static native _Picker_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _Picker_Create(): pointer
  @ani.unsafe.Direct
  static native _Picker_IsSupported(self: pointer): int
  @ani.unsafe.Direct
  static native _Picker_PickPhoto(self: pointer): int
  @ani.unsafe.Direct
  static native _Picker_CancelPick(self: pointer): int
  @ani.unsafe.Direct
  static native _Picker_IsPicking(self: pointer): int
  static native _Picker_WaitForPhoto(self: pointer): object
  @ani.unsafe.Direct
  static native _Picker_UnblockWaitForPhoto(self: pointer): void
  static native _Picker_GetPickedPath(self: pointer): String
  static native _Picker_GetLastErrorText(self: pointer): String
  @ani.unsafe.Direct
  static native _SecureStore_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _SecureStore_Create(): pointer
  static native _SecureStore_GenerateKey(self: pointer, keyAlias: String): int
  static native _SecureStore_HasKey(self: pointer, keyAlias: String): int
  static native _SecureStore_DeleteKey(self: pointer, keyAlias: String): int
  static native _SecureStore_EncryptText(self: pointer, keyAlias: String, plainText: String): String
  static native _SecureStore_DecryptText(self: pointer, keyAlias: String, cipherText: String): String
  @ani.unsafe.Direct
  static native _SecureStore_GetLastResult(self: pointer): int
  static native _SecureStore_GetLastErrorText(self: pointer): String
  @ani.unsafe.Direct
  static native _Sensor_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _Sensor_Create(): pointer
  @ani.unsafe.Direct
  static native _Sensor_GetSensorCount(self: pointer): int
  static native _Sensor_GetSensorName(self: pointer, index: int): String
  @ani.unsafe.Direct
  static native _Sensor_GetSensorType(self: pointer, index: int): int
  @ani.unsafe.Direct
  static native _Sensor_GetSensorPlatformType(self: pointer, index: int): int
  static native _Sensor_GetSensorVendor(self: pointer, index: int): String
  @ani.unsafe.Direct
  static native _Sensor_GetSensorResolution(self: pointer, index: int): double
  @ani.unsafe.Direct
  static native _Sensor_GetSensorMinRateHz(self: pointer, index: int): double
  @ani.unsafe.Direct
  static native _Sensor_GetSensorMaxRateHz(self: pointer, index: int): double
  @ani.unsafe.Direct
  static native _Sensor_IsSensorAvailable(self: pointer, typeId: int): int
  @ani.unsafe.Direct
  static native _Sensor_StartSensor(self: pointer, typeId: int, rateHz: int): int
  static native _Sensor_StopSensor(self: pointer, typeId: int): int
  @ani.unsafe.Direct
  static native _Sensor_IsSensorActive(self: pointer, typeId: int): int
  static native _Sensor_WaitForSensorEvent(self: pointer): object
  static native _Sensor_UnblockWaitForSensorEvent(self: pointer): void
  @ani.unsafe.Direct
  static native _Sensor_GetSensorVersion(self: pointer, typeId: int): int
  @ani.unsafe.Direct
  static native _Sensor_GetSensorValueCount(self: pointer, typeId: int): int
  @ani.unsafe.Direct
  static native _Sensor_GetSensorValue(self: pointer, typeId: int, index: int): double
  @ani.unsafe.Direct
  static native _Sensor_GetSensorTimestamp(self: pointer, typeId: int): long
  @ani.unsafe.Direct
  static native _Sensor_GetSensorAccuracy(self: pointer, typeId: int): int
  @ani.unsafe.Direct
  static native _Sensor_GetLastErrorCode(self: pointer): int
  static native _Sensor_GetLastErrorText(self: pointer): String
}
