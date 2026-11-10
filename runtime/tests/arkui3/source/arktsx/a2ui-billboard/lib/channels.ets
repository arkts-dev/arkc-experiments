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

import { memo } from 'arkui.incremental.runtime.annotations'
import { globalMutableState, MutableState, RepeatByArray, RunEffect } from 'arkui.incremental.runtime'
import {
    Alignment,
    AmbientTheme,
    AnimatedVisibility,
    Button,
    ButtonSizeType,
    Color,
    Column,
    Container,
    PersistentStorage,
    Row,
    ScrollableColumn,
    SizePolicy,
    Text,
    TextField,
    TextStyle,
    RoundedCorners,
    indents,
    rememberTextFieldState,
    roundedCorners,
    stroke,
} from 'arktsx.ui'
import { FontStyle } from 'arktsx.graphics'
import { DynamicValue, SmartyInteractiveStream } from 'arktsx.a2ui'

/**
 * A single "TV channel": a digit key plus the prompt that drives it. Pressing
 * the digit sends the prompt to smarty, which generates changing interactive
 * A2UI content for that topic using all of its tools (LLM knowledge, web
 * search, browser, …). The prompt is editable in the channel dialog and is
 * mutated in place by the dialog's TextField (`onValueChanged`).
 */
export class BillboardChannel {
    readonly channelNumber: int
    // Persistent MutableState (chat-app pattern): the prompt edits in the
    // channel dialog write straight through to the app's persistent storage.
    prompt: MutableState<string>

    constructor(channelNumber: int, prompt: MutableState<string>) {
        this.channelNumber = channelNumber
        this.prompt = prompt
    }
}

/**
 * Whether the channel-config dialog is open. Module-scope (not an instance
 * field) so the window-level onKeyDown in billboardApp can read it — that
 * handler is a keyboard *root* handler and runs before the focused component's
 * `consumeEvents` gate, so Escape closes the dialog even while a TextField is
 * focused.
 */
export const billboardConfigVisible: MutableState<boolean> = globalMutableState<boolean>(false)

/**
 * Whether the LLM settings dialog is open — same module-scope rationale as
 * `billboardConfigVisible`.
 */
export const billboardSettingsVisible: MutableState<boolean> = globalMutableState<boolean>(false)

/**
 * Client-side state for the "TV channel by prompt" feature. Owned by the plain
 * launcher (created outside any memo scope — a coroutine scope may not be
 * created inside a remember scope) and handed into the app component. Its
 * fields use `mutableState` so the dialog and key handling stay reactive.
 */
export class BillboardChannels {
    // globalMutableState (not mutableState): the instance is created inside the
    // app's `remember` scope (see BillboardApp), so its fields must not be
    // auto-disconnected when that memo scope re-evaluates — matching how the
    // a2ui SurfaceManager holds its surfaceIds.
    readonly channels: MutableState<BillboardChannel[]>
    readonly configVisible: MutableState<boolean> = billboardConfigVisible
    readonly activeChannel: MutableState<int> = globalMutableState<int>(-1)
    /** True while a channel's slide is still being generated — the client shows the placeholder. */
    readonly generating: MutableState<boolean> = globalMutableState<boolean>(false)
    /**
     * Why the active channel's slide is not being composed: the last LLM failure
     * the server reported, empty while the model is reachable. A channel that
     * cannot reach its model would otherwise sit on the placeholder counting up
     * "PREPARING CONTENT" for as long as it is left on screen, which is
     * indistinguishable from one that is merely slow.
     */
    readonly lastLlmError: MutableState<string> = globalMutableState<string>('')
    /** Bumped on every active-channel slide delivery, so the aesthetic judge re-runs per slide (not per surface). */
    readonly slideVersion: MutableState<int> = globalMutableState<int>(0)
    /** Bumped on every `request_aesthetics` from the server, so the judge runs only when the generator asks — never on an incremental delivery. */
    readonly judgeRequest: MutableState<int> = globalMutableState<int>(0)

    constructor(storage: PersistentStorage) {
        this.channels = globalMutableState<BillboardChannel[]>(BillboardChannels.defaultChannels(storage))
        console.log(`[billboard] channels loaded: ${this.channels.value.length}`)
        for (const c of this.channels.value) {
            console.log(`[billboard]   channel ${c.channelNumber}: ${c.prompt.value}`)
        }
    }

    // Prompts are persistent settings (chat-app pattern): each channel's prompt
    // is a storage-backed MutableState seeded from the default, so edits in the
    // channel dialog survive a restart.
    static defaultChannels(storage: PersistentStorage): BillboardChannel[] {
        const channel = (n: int, defaultPrompt: string): BillboardChannel =>
            new BillboardChannel(n, storage.getState<string>(`billboardChannelPrompt${n}`, defaultPrompt))
        return [
            channel(1, "Advanced physics for second grade schoolchildren"),
            channel(2, "Space exploration news and recent discoveries"),
            channel(3, "Wildlife and ocean life documentary feed"),
            channel(4, "World history in five-minute chapters"),
            channel(5, "Classical music composers and their works"),
            channel(6, "Mathematics puzzles and elegant proofs"),
            channel(7, "Beautiful women from all around the world"),
            channel(8, "Chinese history moments"),
            channel(9, "AI technologies and news"),
        ]
    }

    /** The channel registered for a digit key, if any. */
    channelFor(channelNumber: int): BillboardChannel | undefined {
        for (const channel of this.channels.value) {
            if (channel.channelNumber === channelNumber) return channel
        }
        return undefined
    }

    /**
     * Switch to a channel. Channel 0 is the feed — the deterministic poller —
     * so no prompt is sent; the server resumes/cycles it. Channels 1-9 send
     * their prompt to smarty, which routes it through the full agent (tools
     * included) and streams the generated A2UI back to this client.
     */
    switchTo(stream: SmartyInteractiveStream, channelNumber: int): void {
        if (channelNumber === 0) {
            this.activeChannel.value = 0
            this.generating.value = false
            this.lastLlmError.value = ''
            const context = new Map<string, DynamicValue>()
            context.set("number", 0.0)
            stream.sendAction('switchChannel', context).catch((e: Object): void => {
                console.error(`[billboard] switchChannel(feed) failed: ${e}`)
            })
            return
        }
        const channel = this.channelFor(channelNumber)
        if (channel === undefined) {
            console.error(`[billboard] no channel for ${channelNumber}; have ${this.channels.value.length} channels`)
            return
        }
        this.activeChannel.value = channelNumber
        // Show the placeholder immediately (the previous slide stays stale until
        // the new one arrives) so the viewer sees progress, not a hang. The
        // previous channel's failure is not this one's.
        this.generating.value = true
        this.lastLlmError.value = ''
        const context = new Map<string, DynamicValue>()
        context.set("number", channelNumber.toDouble())
        context.set("prompt", channel.prompt.value)
        stream.sendAction('switchChannel', context).catch((e: Object): void => {
            console.error(`[billboard] switchChannel(${channelNumber}) failed: ${e}`)
        })
    }

    /**
     * R: compose the next slide now instead of waiting for the refresh tick.
     *
     * Deliberately routed through the same `switchChannel` action the timer
     * sends — the server treats it as a new beat and drops its build script
     * immediately, so an on-demand refresh and a scheduled one travel one path.
     * Channel 0 is the feed, whose "next" is the next source in its rotation.
     */
    refresh(stream: SmartyInteractiveStream): void {
        // `activeChannel` starts at -1 (nothing tuned yet), and the rest of the
        // client reads <= 0 as feed mode — so R before any digit advances the
        // feed rather than refusing.
        const active = this.activeChannel.value
        if (active <= 0) {
            this.switchTo(stream, 0)
            return
        }
        const channel = this.channelFor(active)
        if (channel === undefined) {
            console.error(`[billboard] refresh: no channel ${active} to regenerate`)
            return
        }
        // Deliberately NOT via switchTo: that raises `generating`, which swaps
        // the rendered surface for the placeholder — an on-demand refresh would
        // blank the board until the next beat lands. The slide on screen stays
        // until its replacement actually arrives.
        const context = new Map<string, DynamicValue>()
        context.set("number", active.toDouble())
        context.set("prompt", channel.prompt.value)
        stream.sendAction('switchChannel', context).catch((e: Object): void => {
            console.error(`[billboard] refresh(${active}) failed: ${e}`)
        })
    }

    /** Toggle the channel configuration dialog. */
    toggleConfig(): void {
        this.configVisible.value = !this.configVisible.value
    }
}

/**
 * Client-side LLM config for channel generation (endpoint + key + model),
 * editable via the S settings dialog or the OnGrasp handler. Owned by the
 * launcher and seeded from persisted settings (chat-app pattern: the client
 * owns keys/endpoints/models — never read from the environment). `apply` pushes
 * the current values to smarty, which re-resolves its billboard LLM and
 * (re)starts the feed/agents on the new config.
 */
export class BillboardLlmSettings {
    readonly endpoint: MutableState<string>
    readonly key: MutableState<string>
    readonly model: MutableState<string>
    readonly visible: MutableState<boolean> = billboardSettingsVisible

    constructor(storage: PersistentStorage) {
        // Persistent settings (chat-app pattern): read straight from storage —
        // the stored value wins, so endpoint/key/model edited in the S dialog
        // survive a restart.
        this.endpoint = storage.getState<string>('billboardEndpoint', '')
        this.key = storage.getState<string>('billboardApiKey', '')
        this.model = storage.getState<string>('billboardModel', '')
    }

    toggle(): void {
        this.visible.value = !this.visible.value
    }

    /** Send the current endpoint/key/model to smarty (`setLlm`). */
    apply(stream: SmartyInteractiveStream): void {
        const context = new Map<string, DynamicValue>()
        context.set("endpoint", this.endpoint.value)
        context.set("key", this.key.value)
        context.set("model", this.model.value)
        stream.sendAction('setLlm', context).catch((e: Object): void => {
            console.error(`[billboard] setLlm failed: ${e}`)
        })
    }
}

/** One editable channel row: a number chip plus a prompt TextField that persists back to the channel. */
@memo
function ChannelRow(channel: BillboardChannel): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 12,
        alignment: Alignment.StartCenter,
    }) {
        Container({
            width: 44,
            height: 44,
            color: AmbientTheme().colors.base.primary,
            corners: roundedCorners(10),
            alignment: Alignment.Center,
        }) {
            Text(channel.channelNumber.toString(), {
                fontSize: 20,
                fontStyle: FontStyle.BOLD,
                color: AmbientTheme().colors.foreground.button,
            })
        }
        const promptState = rememberTextFieldState(channel.prompt.value)
        // The prompt is a reactive MutableState; `rememberTextFieldState` seeds
        // once, so a value changed while the dialog is open (e.g. a persisted
        // edit) would otherwise leave the field frozen. Sync it back on change.
        RunEffect(channel.prompt.value, (value: string): void => {
            if (promptState.text !== value) {
                promptState.text = value
            }
        })
        TextField(promptState, {
            placeholderText: 'channel prompt',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(10),
            height: 44,
            widthPolicy: SizePolicy.Stretched,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
            fontSize: 20,
            // Block the ancestor OnKeyDown handler while this field is focused,
            // so typing a "c"/"s"/digit doesn't toggle dialogs or switch channel.
            consumeEvents: true,
            onValueChanged: (value: string): void => { channel.prompt.value = value },
        })
    }
}

/** The centered panel body: header + the channel list. */
@memo
function ChannelConfigPanel(channels: BillboardChannels): void {
    Container({
        color: AmbientTheme().colors.background.surface,
        width: 720,
        heightPolicy: SizePolicy.Wrapped,
        corners: RoundedCorners.dp(18),
        padding: indents(20),
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 14,
        }) {
            Text('CHANNELS', {
                fontSize: 20,
                fontStyle: FontStyle.BOLD,
                color: AmbientTheme().colors.foreground.level1,
            })
            Text('digit 1-9 switch channel · 0 / Space = feed · C closes · edit a prompt to change a channel', {
                fontSize: 13,
                color: AmbientTheme().colors.foreground.level2,
            })
            ScrollableColumn({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                // Tall enough to show all 9 channel rows without scrolling
                // (9 * 44px rows + 8 * 10px gaps = 476).
                maxHeight: 480,
                contentGap: 10,
            }) {
                RepeatByArray(channels.channels.value,
                    (channel: BillboardChannel): int => channel.channelNumber,
                    (channel: BillboardChannel): void => { ChannelRow(channel) })
            }
        }
    }
}

/**
 * The channel configuration dialog — a full-bleed backdrop with a centered
 * panel, shown while `channels.configVisible` is true. `disposeOnHide` means a
 * reopened dialog re-reads the (possibly edited) prompts from the channels.
 */
@memo
export function ChannelConfigDialog(channels: BillboardChannels): void {
    AnimatedVisibility(channels.configVisible.value, {
        clippable: true,
        animateHeight: true,
        disposeOnHide: true,
        slide: Alignment.CenterTop,
    }) {
        Container({
            color: Color.Black.withAlpha(80),
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
            onClick: () => { channels.configVisible.value = false },
        }) {
            ChannelConfigPanel(channels)
        }
    }
}

/** One labelled LLM setting row: a caption above a TextField that writes back to the setting. */
@memo
function LlmField(label: string, value: string, onValueChanged: (value: string) => void): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 6,
    }) {
        Text(label, {
            fontSize: 13,
            fontStyle: FontStyle.BOLD,
            color: AmbientTheme().colors.foreground.level2,
        })
        const state = rememberTextFieldState(value)
        // `value` is a reactive @memo parameter (the parent re-passes the
        // setting's `.value`); seed-once would freeze the field when the setting
        // changes externally (e.g. an OnGrasp command while the dialog is open).
        RunEffect(value, (v: string): void => {
            if (state.text !== v) {
                state.text = v
            }
        })
        TextField(state, {
            placeholderText: label,
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(10),
            height: 44,
            widthPolicy: SizePolicy.Stretched,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
            fontSize: 18,
            // Block the ancestor OnKeyDown handler while this field is focused,
            // so typing an endpoint/key/model containing "c"/"s"/digits doesn't
            // toggle dialogs or switch channel.
            consumeEvents: true,
            onValueChanged: onValueChanged,
        })
    }
}

/** The centered LLM settings panel body: header + endpoint/key/model fields + an Apply button. */
@memo
function LlmSettingsPanel(settings: BillboardLlmSettings, stream: SmartyInteractiveStream): void {
    Container({
        color: AmbientTheme().colors.background.surface,
        width: 720,
        heightPolicy: SizePolicy.Wrapped,
        corners: RoundedCorners.dp(18),
        padding: indents(20),
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 14,
        }) {
            Text('LLM SETTINGS', {
                fontSize: 20,
                fontStyle: FontStyle.BOLD,
                color: AmbientTheme().colors.foreground.level1,
            })
            Text('S or Apply closes and applies · channels generate content with this endpoint / key / model', {
                fontSize: 13,
                color: AmbientTheme().colors.foreground.level2,
            })
            LlmField('endpoint', settings.endpoint.value, (value: string): void => { settings.endpoint.value = value })
            LlmField('api key', settings.key.value, (value: string): void => { settings.key.value = value })
            LlmField('model', settings.model.value, (value: string): void => { settings.model.value = value })
            Button({
                text: 'Apply',
                buttonSize: ButtonSizeType.Large,
                widthPolicy: SizePolicy.Stretched,
                onClick: (): void => {
                    settings.apply(stream)
                    settings.visible.value = false
                },
            })
        }
    }
}

/**
 * The LLM settings dialog — a full-bleed backdrop with a centered panel,
 * shown while `settings.visible` is true (S key). Pressing S again, or the
 * Apply button, closes it and applies the config; clicking the backdrop just
 * closes without applying.
 */
@memo
export function LlmSettingsDialog(settings: BillboardLlmSettings, stream: SmartyInteractiveStream): void {
    AnimatedVisibility(settings.visible.value, {
        clippable: true,
        animateHeight: true,
        disposeOnHide: true,
        slide: Alignment.CenterTop,
    }) {
        Container({
            color: Color.Black.withAlpha(80),
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
            onClick: () => { settings.visible.value = false },
        }) {
            LlmSettingsPanel(settings, stream)
        }
    }
}
