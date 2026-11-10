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

export class Command {
    readonly name: string
    private _description: string
    readonly options: OptionDef[]
    readonly positionals: PositionalDef[]
    readonly subcommands: Command[]
    private actionFn: ((args: Args) => void) | undefined
    private _allowUnknownOptions: boolean

    constructor(name: string, description?: string) {
        this.name = name
        this._description = description !== undefined ? description! : ""
        this.options = []
        this.positionals = []
        this.subcommands = []
        this.actionFn = undefined
        this._allowUnknownOptions = false
    }

    allowUnknownOptions(allow?: boolean): Command {
        this._allowUnknownOptions = allow === undefined ? true : allow!
        return this
    }

    allowsUnknown(): boolean {
        return this._allowUnknownOptions
    }

    description(text: string): Command {
        this._description = text
        return this
    }

    descriptionText(): string {
        return this._description
    }

    flag(name: string, shortName: string, help: string): Command {
        this.options.push(new OptionDef(name, shortName, ArgType.FLAG, help, "false", true, false))
        return this
    }

    stringOption(name: string, shortName: string, help: string, def?: string): Command {
        const hasDefault = def !== undefined
        this.options.push(new OptionDef(name, shortName, ArgType.STRING, help,
            hasDefault ? def! : "", hasDefault, !hasDefault))
        return this
    }

    intOption(name: string, shortName: string, help: string, def?: int): Command {
        const hasDefault = def !== undefined
        const dv = hasDefault ? def!.toString() : ""
        this.options.push(new OptionDef(name, shortName, ArgType.INT, help, dv, hasDefault, !hasDefault))
        return this
    }

    floatOption(name: string, shortName: string, help: string, def?: float): Command {
        const hasDefault = def !== undefined
        const dv = hasDefault ? def!.toString() : ""
        this.options.push(new OptionDef(name, shortName, ArgType.FLOAT, help, dv, hasDefault, !hasDefault))
        return this
    }

    argument(name: string, help: string, required?: boolean): Command {
        const isRequired = required === undefined ? true : required!
        this.positionals.push(new PositionalDef(name, help, isRequired))
        return this
    }

    action(fn: (args: Args) => void): Command {
        this.actionFn = fn
        return this
    }

    hasAction(): boolean {
        return this.actionFn !== undefined
    }

    runAction(args: Args): void {
        if (this.actionFn !== undefined) {
            this.actionFn!(args)
        }
    }

    addCommand(cmd: Command): Command {
        this.subcommands.push(cmd)
        return this
    }
}
