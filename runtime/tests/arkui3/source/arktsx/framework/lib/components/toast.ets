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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    RepeatByArray,
    mutableState,
    remember,
    rememberMutableState,
    numberAnimation,
    rememberAnimatedState,
} from 'arkui.incremental.runtime'
import { PointerEvent } from 'arktsx.graphics'
import { Alignment } from '../layout/alignment'
import { Row, Column } from '../layout/flow'
import { Text } from './text'
import { Style } from './style'
import { Container } from '../layout/box'
import { Component, UseStyle, UseComponentInfo } from './component'
import { SizePolicy } from '../layout/policy'
import { indents } from '../layout/indents'
import { roundedCorners } from '../graphics/corners'
import { shadow } from '../graphics/shadow'
import { AnimatedVisibility, AnimatedOptions } from './animated/visibility'
import { ThemeStyle, AmbientTheme } from '../theme/theme'

export enum ToastPosition {
    Top, Center, Bottom,
}

export interface ToastStyle extends Style {
    // @SuppressWarnings("optional-interface-property")
    duration?: int
    // @SuppressWarnings("optional-interface-property")
    toastPosition?: ToastPosition
    // @SuppressWarnings("optional-interface-property")
    animation?: AnimatedOptions
}


export interface ToastEntry {
    readonly id: int
    text: string
    duration: int
}

export class ToastState {
    entries: Array<ToastEntry> = new Array<ToastEntry>()
    readonly version: MutableState<int>
    private nextId: int = 0

    constructor() {
        this.version = mutableState<int>(0)
    }

    show(text: string, duration?: int): void {
        const entry: ToastEntry = { id: this.nextId++, text, duration: duration ?? 3000 }
        const updated = new Array<ToastEntry>()
        for (let i = 0; i < this.entries.length; i++) {
            updated.push(this.entries[i])
        }
        updated.push(entry)
        this.entries = updated
        this.version.value = this.version.value + 1
    }

    dismiss(id: int): void {
        const updated = new Array<ToastEntry>()
        for (let i = 0; i < this.entries.length; i++) {
            if (this.entries[i].id !== id) updated.push(this.entries[i])
        }
        this.entries = updated
        this.version.value = this.version.value + 1
    }
}
@memo
export function rememberToastState(): ToastState {
    return remember(() => new ToastState())
}

@memo
function ToastBarItem(item: ToastEntry, state: ToastState): void {
    const visible = rememberMutableState<boolean>(true)
    const anim = rememberAnimatedState<number>(() => numberAnimation({
        duration: item.duration,
        onEnd: () => { visible.value = false },
    }, 0.0, 1.0), true)
    AnimatedVisibility(visible.value, {
        duration: 300,
        visibleOnAppear: true,
        onHide: {
            duration: 200,
            // Dismiss once the exit transition completes so the fade-out plays.
            onProgress: (progress: number): void => {
                if (progress <= 0) state.dismiss(item.id)
            },
        },
        disposeOnHide: true,
    }) {
        // Read the animated value inside the content scope so the timer stays
        // subscribed and onEnd fires after `duration` to start the exit transition.
        anim.value
        Container({
            corners: roundedCorners(12),
            backgroundColor: AmbientTheme().colors.background.surface,
            shadow: shadow(4, AmbientTheme().colors.foreground.level1.withAlpha(80), false),
            padding: indents(16, 12),
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            maxWidth: 320,
            maxHeight: 120,
            consumeEvents: true,
            onPointerDown: (event: PointerEvent) => { visible.value = false },
        }) {
            Row({ contentGap: 8, contentAlignment: Alignment.Center }) {
                Text(item.text, { textColor: AmbientTheme().colors.foreground.level1, fontSize: 15 })
            }
        }
    }
}

@memo
function ToastBar(version: int, entries: Array<ToastEntry>, state: ToastState): void {
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        // Spacer pushes toasts to the bottom.
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
        Row({ widthPolicy: SizePolicy.Stretched }) {
            Container({ widthPolicy: SizePolicy.Stretched })
            Column({ contentGap: 8 }) {
                RepeatByArray(entries, (item: ToastEntry) => item.id, (item: ToastEntry) => {
                    ToastBarItem(item, state)
                })
            }
            Container({ widthPolicy: SizePolicy.Stretched })
        }
    }
}

@memo
export function ToastHost(state: ToastState): void {
    state.version.value
    ToastBar(state.version.value, state.entries, state)
}
