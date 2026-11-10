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

import { ApplicationControl } from "arktsx.ui"
import { Libc, File, OpenFlags, FileMode } from "arktsx.libc"
import { DirectBuffer, Process } from "arktsx.io"

export async function captureFrames(control: ApplicationControl, numFrames: int, filePrefix: string): Promise<void> {
     const pid = Libc.getpid()
     for (let i = 0; i < numFrames; i++) {
         const frameData = await control.getFrameData()
         if (frameData === undefined) {
             console.log(`Frame ${i}: window closed`)
             break
         }
         let pngData: DirectBuffer
         try {
             pngData = frameData.toPNG()
         } catch (e) {
             console.error(`Failed to encode frame ${i} to PNG: ${e}`)
             frameData.dispose()
             continue
         }
         try {
             const filePath = `${filePrefix}-${i}.png`
             const file = File.open(filePath, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
                 FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
             if (file.getFd() < 0) {
                 console.error(`Failed to open ${filePath}: ${Libc.strerror_current()}`)
                 continue
             }
             const bytesWritten = file.writePointer(pngData.address(), pngData.length())
             file.close()
             if (bytesWritten !== pngData.length()) {
                 console.error(`Partial write to ${filePath}, wrote ${bytesWritten} of ${pngData.length()} bytes`)
             } else {
                 console.log(`Saved frame ${i} to ${filePath}`)
             }
         } finally {
             pngData.close()
         }
         frameData.dispose()
     }
}