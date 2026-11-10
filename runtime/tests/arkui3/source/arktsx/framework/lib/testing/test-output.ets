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

import { Bitmap, EncodedImageFormat } from "arktsx.graphics"
import { DirectBuffer, FileStream, ensureDirSync } from "arktsx.io"
import { FileMode, OpenFlags } from "arktsx.libc"
import { writeFileSync, readFileSync } from "arktsx.io"

async function savePNG(buffer: DirectBuffer, filePath: string): Promise<void> {
    console.log(`[savePNG] Writing ${buffer.length()} bytes to ${filePath}`)
    const stream = FileStream.open(filePath, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
    try {
        let totalWritten = 0
        const size = buffer.length()
        while (totalWritten < size) {
            const bytesWritten = await stream.write(buffer, totalWritten, size - totalWritten)
            if (bytesWritten <= 0) {
                throw new Error(`write returned ${bytesWritten} for ${filePath} at offset ${totalWritten}`)
            }
            totalWritten += bytesWritten
        }
    } finally {
        stream.close()
    }
}

export class TestOutputWriter {
    private testName: string
    private goldenBaseDir: string
    private mode: string

    constructor(testName: string, goldenBaseDir: string, mode: string) {
        this.testName = testName
        this.goldenBaseDir = goldenBaseDir
        this.mode = mode
    }

    goldenImagePath(stepName: string): string {
        return `${this.goldenBaseDir}/${this.testName}/${stepName}.png`
    }

    goldenSemanticsPath(stepName: string): string {
        return `${this.goldenBaseDir}/${this.testName}/${stepName}.json`
    }

    failureActualImagePath(stepName: string): string {
        return `/tmp/${this.testName}/${stepName}_image_actual.png`
    }

    failureExpectedImagePath(stepName: string): string {
        return `/tmp/${this.testName}/${stepName}_image_expected.png`
    }

    failureDiffImagePath(stepName: string): string {
        return `/tmp/${this.testName}/${stepName}_image_diff.png`
    }

    failureActualSemanticsPath(stepName: string): string {
        return `/tmp/${this.testName}/${stepName}_semantics_actual.json`
    }

    failureExpectedSemanticsPath(stepName: string): string {
        return `/tmp/${this.testName}/${stepName}_semantics_expected.json`
    }

    failureDiffSemanticsPath(stepName: string): string {
        return `/tmp/${this.testName}/${stepName}_semantics_diff.txt`
    }

    ensureGoldenDir(): void {
        ensureDirSync(`${this.goldenBaseDir}/${this.testName}`)
    }

    ensureFailureDir(): void {
        ensureDirSync(`/tmp/${this.testName}`)
    }

    async saveGoldenImage(stepName: string, pngBuffer: DirectBuffer): Promise<void> {
        const path = this.goldenImagePath(stepName)
        await savePNG(pngBuffer, path)
    }

    saveGoldenSemantics(stepName: string, json: string): void {
        const path = this.goldenSemanticsPath(stepName)
        writeFileSync(path, json)
    }

    async saveFailureImage(stepName: string, actualPng: DirectBuffer, expectedPng: DirectBuffer, diffBitmap?: Bitmap): Promise<void> {
        this.ensureFailureDir()
        await savePNG(actualPng, this.failureActualImagePath(stepName))
        await savePNG(expectedPng, this.failureExpectedImagePath(stepName))
        if (diffBitmap) {
            const image = diffBitmap.makeImage()
            const data = image.encodeToData(EncodedImageFormat.PNG, 100)
            if (data) {
                const buf = new DirectBuffer(data.writableData(), data.size, data)
                try {
                    await savePNG(buf, this.failureDiffImagePath(stepName))
                } finally {
                    buf.close()
                }
            }
        }
    }

    saveFailureSemantics(stepName: string, actualJson: string, expectedJson: string, diffText: string): void {
        this.ensureFailureDir()
        writeFileSync(this.failureActualSemanticsPath(stepName), actualJson)
        writeFileSync(this.failureExpectedSemanticsPath(stepName), expectedJson)
        writeFileSync(this.failureDiffSemanticsPath(stepName), diffText)
    }

    readGoldenSemantics(stepName: string): string | undefined {
        const path = this.goldenSemanticsPath(stepName)
        try {
            return readFileSync(path)
        } catch (_) {
            return undefined
        }
    }
}
