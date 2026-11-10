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

export class Args {
    private values: Map<string, string>
    private positionals: string[]
    private positionalNames: string[]
    private unknown: string[]

    constructor(
        values: Map<string, string>,
        positionals: string[],
        positionalNames: string[],
        unknown?: string[]
    ) {
        this.values = values
        this.positionals = positionals
        this.positionalNames = positionalNames
        this.unknown = unknown !== undefined ? unknown! : []
    }

    has(name: string): boolean {
        return this.values.has(name)
    }

    flag(name: string): boolean {
        const v = this.values.get(name)
        if (v === undefined) {
            return false
        }
        return v === "true"
    }

    getString(name: string): string | undefined {
        const v = this.values.get(name)
        if (v === undefined) {
            return undefined
        }
        return v
    }

    getInt(name: string): int | undefined {
        const v = this.values.get(name)
        if (v === undefined) {
            return undefined
        }
        const parsed = parseInt(v)
        if (isNaN(parsed)) {
            return undefined
        }
        return parsed.toInt()
    }

    getFloat(name: string): float | undefined {
        const v = this.values.get(name)
        if (v === undefined) {
            return undefined
        }
        const parsed = parseFloat(v)
        if (isNaN(parsed)) {
            return undefined
        }
        return parsed.toFloat()
    }

    positional(name: string): string | undefined {
        for (let i: int = 0; i < this.positionalNames.length; i++) {
            if (this.positionalNames[i] === name) {
                if (i < this.positionals.length) {
                    return this.positionals[i]
                }
                return undefined
            }
        }
        return undefined
    }

    positionalAt(index: int): string | undefined {
        if (index >= 0 && index < this.positionals.length) {
            return this.positionals[index]
        }
        return undefined
    }

    positionalCount(): int {
        return this.positionals.length
    }

    allPositionals(): string[] {
        const result: string[] = []
        for (let i: int = 0; i < this.positionals.length; i++) {
            result.push(this.positionals[i])
        }
        return result
    }

    unknownOptions(): string[] {
        const result: string[] = []
        for (let i: int = 0; i < this.unknown.length; i++) {
            result.push(this.unknown[i])
        }
        return result
    }

    hasUnknown(): boolean {
        return this.unknown.length > 0
    }

    raw(name: string): string | undefined {
        return this.values.get(name)
    }
}
