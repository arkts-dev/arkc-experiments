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
import {
    Button,
    Text,
    Row,
    Column,
    Modal,
    ButtonVariant,
    TextVariant,
    MockSurface,
} from "arktsx.a2ui"
import {
    indents,
    Container,
} from "arktsx.ui"
import {
    DemoCard,
} from "./utils"

@memo
export function TabModal(): void {
    MockSurface() {
        Row({}) {
            DemoCard("Modal") {
                Column({}) {
                    Text({
                        text: "Modal demonstrates bottom sheet slider:",
                        variant: TextVariant.Body
                    })
                    Text({
                        text: "• Click the trigger button to open the sheet",
                        variant: TextVariant.Caption
                    })
                    Text({
                        text: "• Click the ✕ button to close",
                        variant: TextVariant.Caption
                    })
                    Text({
                        text: "• Click the dimmed backdrop to close",
                        variant: TextVariant.Caption
                    })
                    Text({
                        text: "• Drag sheet down to dismiss",
                        variant: TextVariant.Caption
                    })

                    Modal(
                        { trigger: "triggerBtn", content: "modalBody" },
                        TriggerButton,
                        ModalBody
                    )
                }
            }
        }
    }
}

@memo
function TriggerButton() {
    Column({ id: "triggerBtn" }) {
        Button({ variant: ButtonVariant.Primary }) {
            Text({ text: "Open Modal" })
        }
    }
}

@memo
function ModalBody() {
    Column({ id: "modalBody" }) {
        Text({
            text: "Delete Item",
            variant: TextVariant.H3
        })
        Text({
            text: "Are you sure you want to delete this item? This action cannot be undone.",
            variant: TextVariant.Body
        })

        Row({}) {
            Button({ variant: ButtonVariant.Default }) {
                Text({ text: "Cancel" })
            }
            Button({ variant: ButtonVariant.Primary }) {
                Text({ text: "Delete" })
            }
        }
    }
}
