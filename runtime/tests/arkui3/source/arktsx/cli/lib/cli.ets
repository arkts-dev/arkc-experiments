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

import { Command } from './command'
import { getArgv } from './arg-provider'
import { parse, ParseResult } from './parser'
import { generateHelp } from './help'

export class Cli {
    private _cmd: Command
    private _version: string

    constructor(name: string) {
        this._cmd = new Command(name)
        this._version = ""
    }

    description(text: string): Cli {
        this._cmd.description(text)
        return this
    }

    descriptionText(): string {
        return this._cmd.descriptionText()
    }

    version(v: string): Cli {
        this._version = v
        return this
    }

    versionText(): string {
        return this._version
    }

    allowUnknownOptions(allow?: boolean): Cli {
        this._cmd.allowUnknownOptions(allow)
        return this
    }

    flag(name: string, shortName: string, help: string): Cli {
        this._cmd.flag(name, shortName, help)
        return this
    }

    stringOption(name: string, shortName: string, help: string, def?: string): Cli {
        this._cmd.stringOption(name, shortName, help, def)
        return this
    }

    intOption(name: string, shortName: string, help: string, def?: int): Cli {
        this._cmd.intOption(name, shortName, help, def)
        return this
    }

    floatOption(name: string, shortName: string, help: string, def?: float): Cli {
        this._cmd.floatOption(name, shortName, help, def)
        return this
    }

    argument(name: string, help: string, required?: boolean): Cli {
        this._cmd.argument(name, help, required)
        return this
    }

    addCommand(cmd: Command): Cli {
        this._cmd.addCommand(cmd)
        return this
    }

    command(name: string, description?: string): Command {
        const cmd = new Command(name, description)
        this._cmd.addCommand(cmd)
        return cmd
    }

    parse(argv?: string[]): ParseResult {
        let args: string[]
        if (argv !== undefined) {
            args = argv!
        } else {
            args = getArgv()
        }

        if (args.length === 0) {
            return ParseResult.err("No command-line arguments provided. Set CLI_ARGS env var.")
        }

        const tolerant = this._cmd.allowsUnknown()
        const result = parse(args, this._cmd.options, this._cmd.positionals, this._cmd.subcommands, tolerant)

        if (result.error !== undefined) {
            console.error(`Error: ${result.error!}`)
            console.error("")
            console.error(generateHelp(this._cmd.name, this._cmd.descriptionText(), this._version,
                this._cmd.options, this._cmd.positionals, this._cmd.subcommands))
            return result
        }

        return result
    }

    run(argv?: string[]): void {
        const result = this.parse(argv)
        if (result.error !== undefined) {
            return
        }

        if (result.matchedCommand !== undefined) {
            const cmd = result.matchedCommand!
            if (cmd.hasAction()) {
                cmd.runAction(result.args)
            } else {
                console.error(`Error: no action defined for command '${cmd.name}'`)
            }
            return
        }

        if (this._cmd.subcommands.length > 0) {
            console.error("Error: expected a subcommand")
            console.error("")
            console.error(generateHelp(this._cmd.name, this._cmd.descriptionText(), this._version,
                this._cmd.options, this._cmd.positionals, this._cmd.subcommands))
        }
    }

    help(): string {
        return generateHelp(this._cmd.name, this._cmd.descriptionText(), this._version,
            this._cmd.options, this._cmd.positionals, this._cmd.subcommands)
    }
}
