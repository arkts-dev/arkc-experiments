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

import { OptionDef, PositionalDef, ArgType } from './types'
import { Command } from './command'

function typeLabel(type: ArgType): string {
    if (type === ArgType.FLAG) {
        return ""
    }
    if (type === ArgType.INT) {
        return " <int>"
    }
    if (type === ArgType.FLOAT) {
        return " <float>"
    }
    return " <string>"
}

export function generateHelp(
    name: string,
    description: string,
    version: string,
    options: OptionDef[],
    positionals: PositionalDef[],
    subcommands: Command[]
): string {
    const lines: string[] = []

    let usage = `Usage: ${name}`
    if (options.length > 0) {
        usage += " [options]"
    }
    if (subcommands.length > 0) {
        usage += " <command>"
    }
    for (let i: int = 0; i < positionals.length; i++) {
        const p = positionals[i]
        if (p.required) {
            usage += ` <${p.name}>`
        } else {
            usage += ` [${p.name}]`
        }
    }
    lines.push(usage)

    if (description.length > 0) {
        lines.push("")
        lines.push(description)
    }

    if (version.length > 0) {
        lines.push("")
        lines.push(`Version: ${version}`)
    }

    if (options.length > 0) {
        lines.push("")
        lines.push("Options:")
        const maxLen = maxOptionWidth(options)
        for (let i: int = 0; i < options.length; i++) {
            lines.push(formatOption(options[i], maxLen))
        }
    }

    if (subcommands.length > 0) {
        lines.push("")
        lines.push("Commands:")
        let maxCmdLen: int = 0
        for (let i: int = 0; i < subcommands.length; i++) {
            const len = subcommands[i].name.length
            if (len > maxCmdLen) {
                maxCmdLen = len
            }
        }
        for (let i: int = 0; i < subcommands.length; i++) {
            const cmd = subcommands[i]
            const padding = padRight(cmd.name, maxCmdLen + 4)
            lines.push(`  ${padding}${cmd.descriptionText()}`)
        }
    }

    if (positionals.length > 0) {
        lines.push("")
        lines.push("Arguments:")
        let maxPosLen: int = 0
        for (let i: int = 0; i < positionals.length; i++) {
            let displayName: string = positionals[i].required
                ? `<${positionals[i].name}>`
                : `[${positionals[i].name}]`
            if (displayName.length > maxPosLen) {
                maxPosLen = displayName.length
            }
        }
        for (let i: int = 0; i < positionals.length; i++) {
            let displayName: string = positionals[i].required
                ? `<${positionals[i].name}>`
                : `[${positionals[i].name}]`
            const padding = padRight(displayName, maxPosLen + 4)
            lines.push(`  ${padding}${positionals[i].description}`)
        }
    }

    let result: string = ""
    for (let i: int = 0; i < lines.length; i++) {
        if (i > 0) {
            result += "\n"
        }
        result += lines[i]
    }
    return result
}

function padRight(s: string, width: int): string {
    let result: string = s
    while (result.length < width) {
        result += " "
    }
    return result
}

function maxOptionWidth(options: OptionDef[]): int {
    let maxLen: int = 0
    for (let i: int = 0; i < options.length; i++) {
        const opt = options[i]
        let spec: string = "  "
        if (opt.shortName.length > 0) {
            spec += `-${opt.shortName}, `
        } else {
            spec += "    "
        }
        spec += `--${opt.name}${typeLabel(opt.type)}`
        if (spec.length > maxLen) {
            maxLen = spec.length
        }
    }
    return maxLen
}

function formatOption(opt: OptionDef, maxLen: int): string {
    let spec: string = "  "
    if (opt.shortName.length > 0) {
        spec += `-${opt.shortName}, `
    } else {
        spec += "    "
    }
    spec += `--${opt.name}${typeLabel(opt.type)}`

    let line: string = padRight(spec, maxLen + 4)
    line += opt.description

    if (opt.hasDefault) {
        if (opt.type === ArgType.FLAG) {
            line += " (default: false)"
        } else {
            line += ` (default: ${opt.defaultValue})`
        }
    } else if (opt.required) {
        line += " (required)"
    }

    return line
}
