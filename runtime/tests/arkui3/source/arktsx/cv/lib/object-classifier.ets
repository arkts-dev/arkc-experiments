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

import { DirectBuffer, readFileSync, mapFileSync } from "arktsx.io"
import { ObjectClassifier as NativeObjectClassifier } from "./generated"

// ImageNet object classifier facade. Returns a human-readable object label for
// the dominant object in an RGBA frame.
export class ObjectClassifier {
    private classifier: NativeObjectClassifier
    private labels: string[] = []
    private paramBuf: DirectBuffer | undefined = undefined
    private binBuf: DirectBuffer | undefined = undefined

    constructor() {
        this.classifier = NativeObjectClassifier.create()
    }

    load(paramPath: string, binPath: string, labelsPath: string): boolean {
        const paramBuf = mapFileSync(paramPath)
        const binBuf = mapFileSync(binPath)
        if (this.classifier.load(paramBuf.address(), paramBuf.length(), binBuf.address(), binBuf.length()) !== 0) {
            paramBuf.close()
            binBuf.close()
            return false
        }
        this.paramBuf = paramBuf
        this.binBuf = binBuf
        this.labels = this.parseLabels(readFileSync(labelsPath))
        return true
    }

    classify(rgba: DirectBuffer, width: int, height: int): string {
        const index = this.classifier.classify(rgba.address(), width, height)
        if (index < 0 || index >= this.labels.length) return ""
        return this.labels[index]
    }

    close(): void {
        this.classifier.close()
        if (this.paramBuf !== undefined) this.paramBuf!.close()
        if (this.binBuf !== undefined) this.binBuf!.close()
        this.paramBuf = undefined
        this.binBuf = undefined
    }

    private parseLabels(text: string): string[] {
        const lines = text.split("\n")
        const result: string[] = []
        for (let i = 0; i < lines.length; i++) {
            result.push(this.extractName(lines[i]))
        }
        return result
    }

    // ImageNet format: "n01440764 tench, Tinca tinca" -> "tench"
    private extractName(line: string): string {
        const firstSpace = line.indexOf(" ")
        if (firstSpace < 0) return line
        const rest = line.substring(firstSpace + 1)
        const comma = rest.indexOf(",")
        if (comma > 0) return rest.substring(0, comma)
        return rest
    }
}
