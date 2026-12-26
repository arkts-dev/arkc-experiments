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

export class AudioNativeModule {
  static {
    registerNativeModuleLibraryName("InteropNativeModule", "AudioNativeModule")
    loadNativeModuleLibrary("AudioNativeModule")
  }
  @ani.unsafe.Direct
  static native _AudioPlayer_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _AudioPlayer_Create(): pointer
  static native _AudioPlayer_Open(self: pointer, sampleRate: int, channels: int, ringBufferSizeBytes: int): int
  @ani.unsafe.Direct
  static native _AudioPlayer_Write(self: pointer, data: pointer, length: int): int
  @ani.unsafe.Direct
  static native _AudioPlayer_Play(self: pointer): int
  @ani.unsafe.Direct
  static native _AudioPlayer_Pause(self: pointer): void
  static native _AudioPlayer_Stop(self: pointer): void
  @ani.unsafe.Direct
  static native _AudioPlayer_SetVolume(self: pointer, volume: float): void
  @ani.unsafe.Direct
  static native _AudioPlayer_IsPlaying(self: pointer): boolean
  @ani.unsafe.Direct
  static native _AudioPlayer_Available(self: pointer): int
  @ani.unsafe.Direct
  static native _AudioPlayer_Buffered(self: pointer): int
  @ani.unsafe.Direct
  static native _AudioPlayer_GetPosition(self: pointer): double
  static native _AudioPlayer_NeedData(self: pointer): object
  static native _AudioPlayer_UnblockNeedData(self: pointer): void
  @ani.unsafe.Direct
  static native _AudioPlayer_GetDeviceCount(): int
  static native _AudioPlayer_GetDeviceName(index: int): String
  @ani.unsafe.Direct
  static native _AudioPlayer_SelectDevice(self: pointer, index: int): void
  @ani.unsafe.Direct
  static native _AudioRecorder_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _AudioRecorder_Create(): pointer
  static native _AudioRecorder_Open(self: pointer, sampleRate: int, channels: int, ringBufferSizeBytes: int): int
  @ani.unsafe.Direct
  static native _AudioRecorder_Start(self: pointer): int
  @ani.unsafe.Direct
  static native _AudioRecorder_Pause(self: pointer): void
  static native _AudioRecorder_Stop(self: pointer): void
  @ani.unsafe.Direct
  static native _AudioRecorder_IsCapturing(self: pointer): boolean
  @ani.unsafe.Direct
  static native _AudioRecorder_Read(self: pointer, output: pointer, maxLength: int): int
  @ani.unsafe.Direct
  static native _AudioRecorder_Available(self: pointer): int
  @ani.unsafe.Direct
  static native _AudioRecorder_GetPosition(self: pointer): double
  static native _AudioRecorder_HasData(self: pointer): object
  static native _AudioRecorder_UnblockHasData(self: pointer): void
  @ani.unsafe.Direct
  static native _AudioRecorder_GetDeviceCount(): int
  static native _AudioRecorder_GetDeviceName(index: int): String
  @ani.unsafe.Direct
  static native _AudioRecorder_SelectDevice(self: pointer, index: int): void
  @ani.unsafe.Direct
  static native _Mp3Decoder_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _Mp3Decoder_Create(): pointer
  static native _Mp3Decoder_InitFile(self: pointer, path: String): int
  @ani.unsafe.Direct
  static native _Mp3Decoder_InitMemory(self: pointer, data: pointer, length: int): int
  @ani.unsafe.Direct
  static native _Mp3Decoder_InitStreaming(self: pointer): int
  @ani.unsafe.Direct
  static native _Mp3Decoder_Feed(self: pointer, data: pointer, length: int): int
  @ani.unsafe.Direct
  static native _Mp3Decoder_FinishStreaming(self: pointer): void
  @ani.unsafe.Direct
  static native _Mp3Decoder_Decode(self: pointer, output: pointer, capacityBytes: int): int
  @ani.unsafe.Direct
  static native _Mp3Decoder_GetSampleRate(self: pointer): int
  @ani.unsafe.Direct
  static native _Mp3Decoder_GetChannels(self: pointer): int
  @ani.unsafe.Direct
  static native _Mp3Decoder_GetDuration(self: pointer): double
  @ani.unsafe.Direct
  static native _Mp3Decoder_SeekTo(self: pointer, seconds: double): void
  @ani.unsafe.Direct
  static native _Mp3Decoder_SeekBy(self: pointer, seconds: double): void
  @ani.unsafe.Direct
  static native _Mp3Decoder_IsFinished(self: pointer): boolean
  @ani.unsafe.Direct
  static native _WavEncoder_GetFinalizer(): pointer
  @ani.unsafe.Direct
  static native _WavEncoder_Create(): pointer
  @ani.unsafe.Direct
  static native _WavEncoder_Open(self: pointer, sampleRate: int, channels: int): int
  @ani.unsafe.Direct
  static native _WavEncoder_Write(self: pointer, pcmData: pointer, length: int): int
  @ani.unsafe.Direct
  static native _WavEncoder_ReadWav(self: pointer, output: pointer, capacity: int): int
  @ani.unsafe.Direct
  static native _WavEncoder_Flush(self: pointer, output: pointer, capacity: int): int
  @ani.unsafe.Direct
  static native _WavEncoder_Close(self: pointer): void
}
