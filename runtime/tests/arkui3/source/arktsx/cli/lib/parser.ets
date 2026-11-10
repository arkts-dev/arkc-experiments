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
import { Args } from './args'
import { Command } from './command'

export class ParseResult {
    readonly args: Args
    readonly matchedCommand: Command | undefined
    readonly error: string | undefined

    private constructor(
        args: Args,
        matchedCommand: Command | undefined,
        error: string | undefined
    ) {
        this.args = args
        this.matchedCommand = matchedCommand
        this.error = error
    }

    static ok(args: Args, matchedCommand?: Command): ParseResult {
        return new ParseResult(args, matchedCommand ?? undefined, undefined)
    }

    static err(error: string): ParseResult {
        const empty = new Args(new Map<string, string>(), [], [], [])
        return new ParseResult(empty, undefined, error)
    }
}

function findOption(options: OptionDef[], name: string): OptionDef | undefined {
    for (let i: int = 0; i < options.length; i++) {
        const opt = options[i]
        if (opt.name === name || opt.shortName === name) {
            return opt
        }
    }
    return undefined
}

function findSubcommand(cmds: Command[], name: string): Command | undefined {
    for (let i: int = 0; i < cmds.length; i++) {
        if (cmds[i].name === name) {
            return cmds[i]
        }
    }
    return undefined
}

export function parse(
    argv: string[],
    options: OptionDef[],
    positionals: PositionalDef[],
    subcommands: Command[],
    allowUnknown?: boolean
): ParseResult {
    const tolerant = allowUnknown === undefined ? false : allowUnknown!
    if (argv.length === 0) {
        return buildResult(options, positionals, new Map<string, string>(), [], [])
    }

    let startIndex: int = 0
    if (argv[0].length > 0 && argv[0][0] !== "-") {
        startIndex = 1
    }

    const values = new Map<string, string>()
    const positionalValues: string[] = []
    const unknownOpts: string[] = []
    let stopParsing: boolean = false
    let matchedSubcommand: Command | undefined = undefined

    for (let i: int = startIndex; i < argv.length; i++) {
        const token = argv[i]

        if (stopParsing) {
            positionalValues.push(token)
            continue
        }

        if (token === "--") {
            stopParsing = true
            continue
        }

        if (token.startsWith("--")) {
            if (token.length === 2) {
                stopParsing = true
                continue
            }

            let name = token.substring(2)
            let eqIdx = name.indexOf("=")
            let rawValue: string | undefined = undefined

            if (eqIdx >= 0) {
                rawValue = name.substring(eqIdx + 1)
                name = name.substring(0, eqIdx)
            }

            const isNegated = name.startsWith("no-") && name.length > 3

            if (isNegated) {
                const baseName = name.substring(3)
                const opt = findOption(options, baseName)
                if (opt !== undefined && opt.type === ArgType.FLAG) {
                    values.set(opt.name, "false")
                    continue
                }
            }

            const opt = findOption(options, name)
            if (opt !== undefined) {
                if (opt.type === ArgType.FLAG) {
                    values.set(opt.name, "true")
                } else {
                    const v = resolveValue(rawValue, argv, i)
                    if (v !== undefined) {
                        if (rawValue === undefined) {
                            i++
                        }
                        values.set(opt.name, v!)
                    } else {
                        return ParseResult.err(`Missing value for --${name}`)
                    }
                }
            } else {
                if (positionalValues.length === 0 && rawValue === undefined) {
                    const cmd = findSubcommand(subcommands, name)
                    if (cmd !== undefined) {
                        matchedSubcommand = cmd
                        const remaining: string[] = [cmd.name]
                        for (let j: int = i + 1; j < argv.length; j++) {
                            remaining.push(argv[j])
                        }
                        const subTolerant = cmd.allowsUnknown() ? true : tolerant
                        const subResult = parse(remaining, cmd.options, cmd.positionals, cmd.subcommands, subTolerant)
                        if (subResult.error !== undefined) {
                            return ParseResult.err(subResult.error!)
                        }
                        positionalValues.push(...subResult.args.allPositionals())
                        for (let k: int = 0; k < cmd.options.length; k++) {
                            const on = cmd.options[k].name
                            const sv = subResult.args.raw(on)
                            if (sv !== undefined) {
                                values.set(on, sv!)
                            }
                        }
                        unknownOpts.push(...subResult.args.unknownOptions())
                        break
                    }
                }
                if (tolerant) {
                    unknownOpts.push(token)
                    if (rawValue === undefined) {
                        const next = resolveValue(undefined, argv, i)
                        if (next !== undefined) {
                            i++
                            unknownOpts.push(next!)
                        }
                    }
                } else {
                    return ParseResult.err(`Unknown option: --${name}`)
                }
            }
            continue
        }

        if (token.startsWith("-") && token.length > 1 && token[1] !== "-") {
            const flags = token.substring(1)
            for (let j: int = 0; j < flags.length; j++) {
                const shortName = flags[j]
                const opt = findOption(options, shortName)
                if (opt !== undefined) {
                    if (opt.type === ArgType.FLAG) {
                        values.set(opt.name, "true")
                    } else {
                        if (j === flags.length - 1) {
                            const next = resolveValue(undefined, argv, i)
                            if (next !== undefined) {
                                i++
                                values.set(opt.name, next!)
                            } else {
                                return ParseResult.err(`Missing value for -${shortName}`)
                            }
                        } else {
                            values.set(opt.name, flags.substring(j + 1))
                            break
                        }
                    }
                } else {
                    if (positionalValues.length === 0) {
                        const cmd = findSubcommand(subcommands, shortName)
                        if (cmd !== undefined) {
                            matchedSubcommand = cmd
                        }
                    }
                    if (matchedSubcommand === undefined) {
                        if (tolerant) {
                            unknownOpts.push(`-${shortName}`)
                        } else {
                            return ParseResult.err(`Unknown option: -${shortName}`)
                        }
                    }
                }
            }
            continue
        }

        if (positionalValues.length === 0) {
            const cmd = findSubcommand(subcommands, token)
            if (cmd !== undefined) {
                matchedSubcommand = cmd
                const remaining: string[] = [cmd.name]
                for (let j: int = i + 1; j < argv.length; j++) {
                    remaining.push(argv[j])
                }
                const subTolerant = cmd.allowsUnknown() ? true : tolerant
                const subResult = parse(remaining, cmd.options, cmd.positionals, cmd.subcommands, subTolerant)
                if (subResult.error !== undefined) {
                    return ParseResult.err(subResult.error!)
                }
                positionalValues.push(...subResult.args.allPositionals())
                for (let k: int = 0; k < cmd.options.length; k++) {
                    const on = cmd.options[k].name
                    const sv = subResult.args.raw(on)
                    if (sv !== undefined) {
                        values.set(on, sv!)
                    }
                }
                unknownOpts.push(...subResult.args.unknownOptions())
                break
            }
            if (subcommands.length > 0) {
                return ParseResult.err(`Unknown command: ${token}`)
            }
        }

        positionalValues.push(token)
    }

    if (matchedSubcommand !== undefined) {
        const mergedOptions = mergeOptionLists(options, matchedSubcommand.options)
        const mergedPositionals = mergePositionalLists(positionals, matchedSubcommand.positionals)
        return buildResult(mergedOptions, mergedPositionals,
            values, positionalValues, unknownOpts, matchedSubcommand)
    }

    return buildResult(options, positionals, values, positionalValues, unknownOpts)
}

function mergeOptionLists(parent: OptionDef[], child: OptionDef[]): OptionDef[] {
    const result: OptionDef[] = []
    for (let i: int = 0; i < parent.length; i++) {
        result.push(parent[i])
    }
    for (let i: int = 0; i < child.length; i++) {
        result.push(child[i])
    }
    return result
}

function mergePositionalLists(parent: PositionalDef[], child: PositionalDef[]): PositionalDef[] {
    const result: PositionalDef[] = []
    for (let i: int = 0; i < parent.length; i++) {
        result.push(parent[i])
    }
    for (let i: int = 0; i < child.length; i++) {
        result.push(child[i])
    }
    return result
}

function resolveValue(rawValue: string | undefined, argv: string[], index: int): string | undefined {
    if (rawValue !== undefined) {
        return rawValue!
    }
    const nextIdx = index + 1
    if (nextIdx < argv.length) {
        const next = argv[nextIdx]
        if (next !== "--" && !next.startsWith("-")) {
            return next
        }
    }
    return undefined
}

function buildResult(
    options: OptionDef[],
    posDefs: PositionalDef[],
    values: Map<string, string>,
    positionalValues: string[],
    unknownOpts: string[],
    matchedCommand?: Command
): ParseResult {
    const result = new Map<string, string>()

    for (let i: int = 0; i < options.length; i++) {
        const opt = options[i]
        const raw = values.get(opt.name)
        if (raw !== undefined) {
            result.set(opt.name, raw!)
        } else if (opt.hasDefault) {
            result.set(opt.name, opt.defaultValue)
        } else if (opt.required) {
            return ParseResult.err(`Missing required option: --${opt.name}`)
        }
    }

    for (let i: int = 0; i < posDefs.length; i++) {
        if (i < positionalValues.length) {
            continue
        }
        if (posDefs[i].required) {
            return ParseResult.err(`Missing required argument: <${posDefs[i].name}>`)
        }
    }

    const posNames: string[] = []
    for (let i: int = 0; i < posDefs.length; i++) {
        posNames.push(posDefs[i].name)
    }

    return ParseResult.ok(new Args(result, positionalValues, posNames, unknownOpts), matchedCommand)
}
