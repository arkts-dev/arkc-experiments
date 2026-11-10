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

import chalk from "chalk"

export class Progress {

    constructor({message = "Progress", barWidth = 30, filledSymbol = '▁', emptySymbol = ' '}) {
        this.message = message
        this.barWidth = barWidth
        this.filledSymbol = filledSymbol
        this.emptySymbol = emptySymbol
        this.lastDrawTime = 0
        this.drawn = false
    }

    drawProgressBar = (progress) => {
        const pct = Math.min(progress, 100);
        const filledWidth = Math.floor(pct / 100 * this.barWidth);
        const emptyWidth = this.barWidth - filledWidth;
        const progressBar = this.filledSymbol.repeat(filledWidth) + this.emptySymbol.repeat(emptyWidth);
        return `${chalk.green(progressBar)} ${pct}%`;
    }

    onProgress(value, limit) {
        const progressPercentage = value === 0 ? 0 : Math.min(Math.floor(value / limit * 100), 100)

        if (process.stdout.isTTY) {
            // Repainting on every data chunk throttles large transfers: each
            // repaint is several blocking TTY writes that stall the stream
            // consumer. Repaint at most 4 times a second — always painting
            // the first and the final (100%) updates.
            const now = Date.now()
            if (this.drawn && progressPercentage !== 100 && now - this.lastDrawTime < 250) {
                return
            }
            this.drawn = true
            this.lastDrawTime = now
            process.stdout.clearLine?.()
            process.stdout.cursorTo?.(0)
            process.stdout.write(`${this.message}: ${this.drawProgressBar(progressPercentage)}`)
        }
    }

    onFinished(finish) {
        process.stdout.write(`\n`);
        finish()
    }
}