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

import {
    Pair,
    OnChangeSupport,
    KeyboardEvent,
    KeyboardEventType,
    KeyboardModifiers,
    Key,
    getTimestamp
} from "arktsx.graphics"

const DOUBLE_SHORTCUT_DELAY_MS = 2000

export type FlagData = object | undefined
/**
 * The action responding to a {@link KeyboardShortcut}.
 */
export type KeyboardShortcutAction = (flag: ActionFlag) => void

export interface KeyboardShortcutOptions {
    /**
     * An optional secondary key for a double shortcut.
     *
     * Should be pressed within a certain short delay after the {@link key} with the {@link modifiers}
     * have been pressed and released.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly secondKey?: Key

    /**
     * The modifiers of the primary {@link key}.
     *
     * @see keyboardModifiers
     */
    readonly modifiers: KeyboardModifiers

    /**
     * A primary shortcut is active independently on the associated {@link ActionFlag}'s state.
     * When {@link primary} is set to false, the shortcut is only active when the flag is enabled,
     * i.e. the {@link ActionFlag.on} state is true.
     *
     * True by default.
     */
    readonly primary: boolean

    /**
     * A response action to the shortcut.
     *
     * The default action switches the flag, unless {@link primary} is set to false, in which case the shortcut
     * has no default action.
     *
     * @see ActionFlag.switch
     */
    action: KeyboardShortcutAction

    // @SuppressWarnings("optional-interface-property")
    readonly description?: string
}

/**
 * A keyboard shortcut which can be assigned to an {@link ActionFlag}.
 */
export interface KeyboardShortcut extends KeyboardShortcutOptions {
    /**
     * The primary key.
     */
    readonly key: Key

    /**
     * Whether the {@link event} matches the shortcut.
     *
     * If the 'secondKey' option is false then check for the single shortcut match,
     * otherwise check for the {@link secondKey} match.
     */
    matches(event: KeyboardEvent, secondKey?: boolean): boolean

    /**
     * Whether the shortcut equals the provided {@link shortcut}.
     */
    equals(shortcut: KeyboardShortcut): boolean

    toString(): string

    // @SuppressWarnings("optional-interface-property")
    readonly description?: string
}

/**
 * Initial options for an {@link ActionFlag}.
 */
export interface ActionFlagOptions {
    /**
     * The flag state.
     */
    // @SuppressWarnings("optional-interface-property")
    on?: boolean

    /**
     * The flag id.
     *
     * When not specified, defaults to a system flag id (see {@link ApplicationOptions.enableDebug}).
     */
    // @SuppressWarnings("optional-interface-property")
    readonly id?: string

    /**
     * Whether the flag is used internally and should not be visible to a user.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly internal?: boolean
}


/**
 * A flag with a boolean {@link on} state, optional {@link data} and {@link shortcuts}.
 */
export interface ActionFlag {
    readonly id: string
    readonly internal: boolean

    /**
     * The flag mnemonic name.
     */
    readonly name: string

    /**
     * The flag state.
     */
    on: boolean

    /**
     * Whether the flag state should be persistent across the app restart.
     */
    readonly persistent: boolean

    /**
     * Optional shortcuts assigned to the flag.
     */
    readonly shortcuts: KeyboardShortcut[]

    /**
     * Optional data associated with the flag.
     */
    data: FlagData

    /**
     * Switches the flag state.
     */
    switchFlag(): void

    /**
     * Adds the {@link callback} on flag switch.
     */
    onSwitch(callback: (flag: ActionFlag) => void): this

    /**
     * Binds this flag's state to the provided {@link flag}'s state,
     * but not in the opposite direction. That is switching this flag will switch
     * the provided {@link flag}.
     */
    bind(flag: ActionFlag): this

    /**
     * Assigns the shortcut to this flag and returns it.
     */
    addShortcut(key: Key, options?: KeyboardShortcutOptions): KeyboardShortcut

    /**
     * Assigns the shortcut to this flag and returns the flag.
     */
    withShortcut(key: Key, options?: KeyboardShortcutOptions): this

    /**
     * Returns an array of {@link KeyboardShortcut.primary} only shortcuts.
     */
    primaryShortcuts(): KeyboardShortcut[]

    toString(): string
}

export class ActionFlagImpl implements ActionFlag {
    public readonly name: string
    public data: FlagData
    public readonly persistent: boolean
    constructor(
        name: string,
        data: FlagData,
        options?: ActionFlagOptions,
        persistent: boolean = false,
        onSwitch?: (flag: ActionFlag) => void
    ) {
        this.name = name
        this.data = data
        this.persistent = persistent
        this.id = options?.id ?? systemFlagId(this.name)
        this.internal = options?.internal ?? false
        this._on = options?.on ?? false
        if (onSwitch) this.onSwitch(onSwitch)
    }

    public readonly id: string
    public readonly internal: boolean
    public readonly shortcuts: KeyboardShortcut[] = []
    private _on: boolean
    protected onSwitchedSupport: OnChangeSupport<ActionFlag> = new OnChangeSupport<ActionFlag>()

    set on(on: boolean) {
        if (this._on == on) {
            return
        }
        this._on = on
        this.onSwitchedSupport.change(this)
    }

    get on(): boolean {
        return this._on
    }

    switchFlag(): void {
        this.on = !this.on
    }

    onSwitch(callback: (flag: ActionFlag) => void): this {
        this.onSwitchedSupport.onChange(callback)
        return this
    }

    bind(flag: ActionFlag): this {
        this.onSwitch(() => { flag.on = this.on })
        return this
    }

    private static warnIfShortcutNotUnique(shortcut: KeyboardShortcut): boolean {
        for (let flag of ActionFlags.getAll()) {
            for (let sh of flag.shortcuts) {
                if (sh.equals(shortcut)) {
                    console.error(`the shortcut '${shortcut}' is already used with the '${flag.name}' flag`)
                    return false
                }
            }
        }
        return true
    }

    addShortcut(key: Key, options?: KeyboardShortcutOptions): KeyboardShortcut {
        return this.addShortcutImpl(key, options)
    }

    withShortcut(key: Key, options?: KeyboardShortcutOptions): this {
        this.addShortcut(key, options)
        return this
    }

    private addShortcutImpl(key: Key, options?: KeyboardShortcutOptions): KeyboardShortcut {
        const shortcut: KeyboardShortcutImpl = new KeyboardShortcutImpl(key, options)
        ActionFlagImpl.warnIfShortcutNotUnique(shortcut)
        this.shortcuts.push(shortcut)
        return shortcut
    }

    primaryShortcuts(): KeyboardShortcut[] {
        let arr: KeyboardShortcut[] = []
        for (let sh of this.shortcuts) {
            if (sh.primary) arr.push(sh)
        }
        return arr
    }

    toString(): string {
        return `ActionFlag {name: '${this.name}', on: ${this.on}, internal: ${this.internal}, persistent: ${this.persistent}, shortcuts: ${this.shortcuts}}`
    }
}

class KeyboardShortcutImpl implements KeyboardShortcut {
    public readonly key: Key
    constructor(
        key: Key,
        options?: KeyboardShortcutOptions
    ) {
        this.key = key
        this.secondKey = options?.secondKey
        this.primary = options?.primary ?? true
        this.modifiers = options?.modifiers ?? KeyboardModifiers.Empty
        this.action = options?.action ?? (this.primary ? (flag: ActionFlag) => flag.switchFlag() : (flag: ActionFlag) => {})
        this.description = options?.description ?? ""
    }

    public readonly secondKey?: Key
    public readonly primary: boolean
    public readonly modifiers: KeyboardModifiers
    public readonly description?: string
    public action: KeyboardShortcutAction

    matches(event: KeyboardEvent, secondKey?: boolean): boolean {
        if (secondKey === true && this.secondKey == event.key)
            return true
        return this.key == event.key && event.modifiers.value == this.modifiers.value
    }

    equals(shortcut: KeyboardShortcut): boolean {
        let match = this.key == shortcut.key && this.modifiers.value == shortcut.modifiers.value
        if (match) {
            match = !this.secondKey || !shortcut.secondKey || this.secondKey == shortcut.secondKey
        }
        return match
    }

    toString(): string {
        let str = this.modifiers.toSimpleString("+")
        if (str.length > 0) str += "+"
        str += Key[this.key]
        if (this.secondKey) str += ` & ${Key[this.secondKey!]}`
        return str
    }
}

/**
 * Manages a set of {@link ActionFlag}'s.
 */
export class ActionFlags {
    private static readonly FLAGS: Map<string/* displayName */, ActionFlag> = new Map<string, ActionFlag>()

    /**
     * Adds new flag. If a flag with the {@link name} already exists, throws Error.
     */
    public static add(
        name: string,
        options?: ActionFlagOptions,
        onSwitch?: (flag: ActionFlag) => void
    ): ActionFlag {
        return ActionFlags.addImpl(name, undefined, options, false, onSwitch)
    }

    /**
     * Adds new flag with data. If a flag with the {@link name} already exists, throws Error.
     */
    public static addWithData(
        name: string,
        data: FlagData,
        options?: ActionFlagOptions,
        onSwitch?: (flag: ActionFlag) => void
    ): ActionFlag {
        return ActionFlags.addImpl(name, data, options, false, onSwitch)
    }

    private static doubleShortcutsCandidates: Pair<ActionFlag, number>[] = []

    /**
     * Checks if the {@link event} matches Any of the registered {@link ActionFlag}'s shortcuts
     * and if so then calls the matched shortcut {@link KeyboardShortcut.action}.
     */
    public static onKeyboardEvent(event: KeyboardEvent): ActionFlag | undefined {
        if (event.type !== KeyboardEventType.Down) return undefined

        const stillWaiting: Pair<ActionFlag, number>[] = []
        for (let match of ActionFlags.doubleShortcutsCandidates) {
            // @SuppressWarnings("mixed-numeric-comparison")
            if (match.second + DOUBLE_SHORTCUT_DELAY_MS > getTimestamp()) {
                for (let shortcut of match.first.shortcuts) {
                    if (shortcut.secondKey == event.key) {
                        ActionFlags.doubleShortcutsCandidates = []
                        shortcut.action(match.first)
                        event.consume()
                        return match.first
                    }
                    stillWaiting.push(match)
                }
            }
        }
        ActionFlags.doubleShortcutsCandidates = stillWaiting

        for (let flag of ActionFlags.getAll()) {
            if (!systemFlagsEnabled() && isSystemFlag(flag))
                continue
            for (let shortcut of flag.shortcuts) {
                if (!shortcut.primary && !flag.on) {
                    continue
                }
                if (shortcut.matches(event)) {
                    if (shortcut.secondKey) {
                        ActionFlags.doubleShortcutsCandidates.push(Pair.create(flag, getTimestamp().toDouble()))
                    } else {
                        shortcut.action(flag)
                        event.consume()
                        return flag
                    }
                }
            }
        }
    }

    private static addImpl(
        name: string,
        data?: FlagData,
        options?: ActionFlagOptions,
        persistent: boolean = false,
        onSwitch?: (flag: ActionFlag) => void
    ): ActionFlag {
        return ActionFlags.register(new ActionFlagImpl(name, data, options, persistent, onSwitch))
    }

    /**
     * Registers the created {@link flag}.
     * If a flag with the same name already exists, returns the existing flag
     * without throwing (allows multiple RunApplication calls).
     */
    protected static register(flag: ActionFlag): ActionFlag {
        const f = ActionFlags.get(flag.name)
        // @SuppressWarnings("implicit-truthiness")
        if (f) return f

        ActionFlags.FLAGS.set(flag.name, flag)
        ActionFlags.allFlagsCache = undefined
        return flag
    }

    static get(name: string): ActionFlag | undefined {
        return ActionFlags.FLAGS.get(name)
    }

    static getWithData(name: string): ActionFlag | undefined {
        const flag = ActionFlags.FLAGS.get(name)
        // @SuppressWarnings("implicit-truthiness")
        return flag?.data ? flag : undefined
    }

    static withData(flag: ActionFlag): ActionFlag | undefined {
        // @SuppressWarnings("implicit-truthiness")
        return flag.data ? flag : undefined
    }

    private static allFlagsCache: ActionFlag[] | undefined = undefined

    static getAll(): ActionFlag[] {
        if (!ActionFlags.allFlagsCache)
            ActionFlags.allFlagsCache = Array.from(ActionFlags.FLAGS.values())
        return ActionFlags.allFlagsCache!
    }

    static dump(): void {
        ActionFlags.getAll().forEach(flag => console.log(flag.toString()))
    }
}

const SYSTEM_ID_PREFIX = "ohos.koala.flag"

function systemFlagsEnabled(): boolean {
    return ActionFlags.get("Koala System Flags")?.on ?? false
}

function systemFlagId(name: string): string {
    return SYSTEM_ID_PREFIX + "." + name.replace(`/[ ]/g`, "")
}

function isSystemFlag(flag: ActionFlag): boolean {
    return flag.id.startsWith(SYSTEM_ID_PREFIX)
}
