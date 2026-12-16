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
    remember,
    mutableState,
    MutableState
} from 'arkui.incremental.runtime'
import {
    OnClick,
    OnPointerDown
} from "./component"
import {
    ComboBox,
    ComboBoxStyle,
    rememberComboBoxState
} from "./combobox"
import {
    Color,
} from "../graphics"
import {
    Alignment,
    Container,
    Row,
    SizePolicy,
    OrientedFlowStyle
} from "../layout"
import {
    Text,
    TextStyle,
    UseTextOptions
} from "./text"
import {
    ThemeStyle
} from "../theme"

export interface ClockStyle extends OrientedFlowStyle {
    /**
     * Specifies a style of a text component if the text property is defined here.
     */
    // @SuppressWarnings("optional-interface-property")
    textStyle?: TextStyle

    // @SuppressWarnings("optional-interface-property")
    comboboxStyle?: ComboBoxStyle
}

export class ClockState {
    private _hours: MutableState<int>
    private _minutes: MutableState<int>
    private _seconds: MutableState<int>

    constructor(
        hours?: int,
        minutes?: int,
        seconds?: int
    ) {
        const curDate = new Date()
        this._hours = mutableState<int>(hours !== undefined ? hours : curDate.getHours())
        this._minutes = mutableState<int>(minutes !== undefined ? minutes : curDate.getMinutes())
        this._seconds = mutableState<int>(seconds !== undefined ? seconds : curDate.getSeconds())
    }

    get hours(): int {
        return this._hours.value
    }
    get minutes(): int {
        return this._minutes.value
    }
    get seconds(): int {
        return this._seconds.value
    }
    set hours(value: int) {
        this._hours.value = value
    }
    set minutes(value: int) {
        this._minutes.value = value
    }
    set seconds(value: int) {
        this._seconds.value = value
    }
}

/**
 * Creates a ClockState
 *
 */
@memo
export function rememberClockState(hours?: int, minutes?: int, seconds?: int): ClockState {
    return remember(() => new ClockState(hours, minutes, seconds))
}

/**
 * 
 */
@memo
export function ComboBoxClock(
    state: ClockState,
    style?: ClockStyle
): void {
    Row(style as OrientedFlowStyle) {
        const separatorStyle = ThemeStyle("Clock", "Separator") as TextStyle
        const fontSize = style?.textStyle?.fontSize ?? separatorStyle.fontSize!
        // hours
        ClockPiece(24, fontSize, state.hours, (hoursValue: int) => {
            state.hours = hoursValue
        }, style?.comboboxStyle)
        Text(":", separatorStyle) {
            UseTextOptions({ fontSize: fontSize })
        }
        // minutes
        ClockPiece(60, fontSize, state.minutes, (minutesValue: int) => {
            state.minutes = minutesValue
        }, style?.comboboxStyle)
        Text(":", separatorStyle) {
            UseTextOptions({ fontSize: fontSize })
        }
        // seconds
        ClockPiece(60, fontSize, state.seconds, (secondsValue: int) => {
            state.seconds = secondsValue
        }, style?.comboboxStyle)
    }
}

@memo
function ClockPiece(
    count: int,
    fontSize: number,
    selected: int,
    onItemChange: (value: int) => void,
    comboboxStyle?: ComboBoxStyle
): void {
    const comboboxState = rememberComboBoxState(false, selected)
    ComboBox(
        comboboxState,
        count,
        comboboxStyle,
        (item: int, selected: boolean) => {
            Container({
                sizePolicy: SizePolicy.Wrapped,
                backgroundColor: Color.Transparent,
            }) {
                const text = item > 9 ? `${item}` : `0${item}`
                if (selected) {
                    Text(text, ThemeStyle("Clock", "Selected") as TextStyle) {
                        UseTextOptions({ fontSize: fontSize })
                    }
                } else {
                    Text(text, ThemeStyle("Clock", "Unselected") as TextStyle) {
                        UseTextOptions({ fontSize: fontSize })
                    }
                    OnClick(() => {
                        comboboxState.expanded = false
                        comboboxState.selectedItem = item
                        onItemChange(item)
                    })
                }
            }
        }
    )
}