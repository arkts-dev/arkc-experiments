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
import { rememberMutableState, MutableState } from "arkui.incremental.runtime"
import {
    Button,
    Text,
    A2UIImage as Image,
    // Icon,
    Video,
    AudioPlayer,
    Row,
    Column,
    A2UIJustify,
    A2UIAlign,
    List,
    Card,
    Tabs,
    Modal,
    Divider,
    TextField,
    CheckBox,
    ChoicePicker,
    Slider,
    DateTimeInput,
    ChoicePickerDisplayStyle,
    ButtonVariant,
    TextVariant,
    ImageVariant,
    ChoicePickerVariant,
    CheckBoxDisplayStyle,
    TextFieldVariant,
    MockSurface,
    DynamicBoolean,
    DynamicStringList,
    DynamicValueResolver,
    Action
} from "arktsx.a2ui"
import {
    DividerAxis,
    indents,
    Container,
    Text as ArkUI3Text,
} from "arktsx.ui"
import {
    DemoCard,
} from "./utils"

@memo
export function TabAssistive(): void {
    MockSurface() {
        Row({}) {
            DemoCard("Date & time input") {
                List({
                }) {
                    DateTimeInput({ value: `2026-02-20T11:33:48.225Z` })
                }
            }
            DemoCard("Images") {
                List({}) {
                    StyledImage("Dog", ImageVariant.SmallFeature, "https://picsum.photos/id/237/200/300")
                    StyledImage("Tower", ImageVariant.SmallFeature, "https://upload.wikimedia.org/wikipedia/commons/thumb/4/4b/La_Tour_Eiffel_vue_de_la_Tour_Saint-Jacques%2C_Paris_ao%C3%BBt_2014_%282%29.jpg/800px-La_Tour_Eiffel_vue_de_la_Tour_Saint-Jacques%2C_Paris_ao%C3%BBt_2014_%282%29.jpg")
                    StyledImage("Icon", ImageVariant.Icon)
                    StyledImage("Avatar", ImageVariant.Avatar)
                    StyledImage("SmallFeature", ImageVariant.SmallFeature)
                    // StyledImage("MediumFeature", ImageVariant.MediumFeature)
                    // StyledImage("LargeFeature", ImageVariant.LargeFeature)
                    // StyledImage("Header", ImageVariant.Header)
                }
            }

            DemoCard("Input Components") {
                Column({}) {
                    StyledChoicePicker()
                    Divider({ axis: DividerAxis.Horizontal })
                    Slider({
                        value: 35,
                        min: 0,
                        max: 100,
                        label: "my slider"
                    })
                    TextField({})
                }
            }

            DemoCard("Components") {
                Column({}) {
                    Button({ variant: ButtonVariant.Primary }) {
                        Text({ text: "Click Primary" })
                    }
                    Button({ variant: ButtonVariant.Borderless }) {
                        Text({ text: "Click Borderless" })
                    }
                    Button({}) {
                        Text({ text: "Click secondary" })
                    }
                    CheckBox({
                        label: "RadioButton",
                        value: true,
                        displayStyle: CheckBoxDisplayStyle.RadioButton
                    })
                    CheckBox({
                        label: "Checkbox",
                        value: true,
                        displayStyle: CheckBoxDisplayStyle.Checkbox
                    })
                    Divider({ axis: DividerAxis.Horizontal })
                    AudioPlayer({ description: "Unknown Artist - Untitled 02" })
                }
            }

            DemoCard("Text") {
                List({}) {
                    Text({ text: "H1 text", variant: TextVariant.H1 })
                    Text({ text: "H2 text", variant: TextVariant.H2 })
                    Text({ text: "H3 text", variant: TextVariant.H3 })
                    Text({ text: "H4 text", variant: TextVariant.H4 })
                    Text({ text: "H5 text", variant: TextVariant.H5 })
                    Text({ text: "Caption text", variant: TextVariant.Caption })
                    Text({ text: "Body text", variant: TextVariant.Body })
                    Text({ text: "text default" })

                    Divider({ axis: DividerAxis.Horizontal })

                    Button({ variant: ButtonVariant.Primary }) {
                        Text({ text: "H1 text, Primary button", variant: TextVariant.H1 })
                    }
                    Button({ variant: ButtonVariant.Primary }) {
                        Text({ text: "H2 text, Primary button", variant: TextVariant.H2 })
                    }
                    Button({ variant: ButtonVariant.Primary }) {
                        Text({ text: "H3 text, Primary button", variant: TextVariant.H3 })
                    }
                    Button({ variant: ButtonVariant.Primary }) {
                        Text({ text: "H4 text, Primary button", variant: TextVariant.H4 })
                    }
                    Button({ variant: ButtonVariant.Primary }) {
                        Text({ text: "H5 text, Primary button", variant: TextVariant.H5 })
                    }
                    Button({ variant: ButtonVariant.Primary }) {
                        Text({ text: "Caption text, Primary button", variant: TextVariant.Caption })
                    }
                    Button({ variant: ButtonVariant.Primary }) {
                        Text({ text: "Body text, Primary button", variant: TextVariant.Body })
                    }

                    Divider({ axis: DividerAxis.Horizontal })

                    Button({ variant: ButtonVariant.Borderless }) {
                        Text({ text: "H1 text, Borderless button", variant: TextVariant.H1 })
                    }
                    Button({ variant: ButtonVariant.Borderless }) {
                        Text({ text: "H2 text, Borderless button", variant: TextVariant.H2 })
                    }
                    Button({ variant: ButtonVariant.Borderless }) {
                        Text({ text: "H3 text, Borderless button", variant: TextVariant.H3 })
                    }
                    Button({ variant: ButtonVariant.Borderless }) {
                        Text({ text: "H4 text, Borderless button", variant: TextVariant.H4 })
                    }
                    Button({ variant: ButtonVariant.Borderless }) {
                        Text({ text: "H5 text, Borderless button", variant: TextVariant.H5 })
                    }
                    Button({ variant: ButtonVariant.Borderless }) {
                        Text({ text: "Caption text, Borderless button", variant: TextVariant.Caption })
                    }
                    Button({ variant: ButtonVariant.Borderless }) {
                        Text({ text: "Body text, Borderless button", variant: TextVariant.Body })
                    }

                    DateTimeInput({ value: `2026-02-20T11:33:48.225Z` })
                }
            }

            DemoCard("TextField") {
                Column({}) {
                    TextField({ variant: TextFieldVariant.LongText, label: "LongText", value: "long text text text text 123456 !#$%^&*" })
                    TextField({ variant: TextFieldVariant.Numeric, label: "Numeric", value: "text 123456 !#$%^&*" })
                    TextField({ variant: TextFieldVariant.ShortText, label: "ShortText", value: "text 123456 !#$%^&*" })
                    TextField({ variant: TextFieldVariant.Obscured, label: "Obscured", value: "password" })
                    TextField({ label: "TextField default", value: "text 123456 !#$%^&*" })
                }
            }

            DemoCard("Tabs static") {
                Tabs({
                    tabs: [
                        { title: "1", child: "firstTab" },
                        { title: "2", child: "secondTab" },
                        { title: "3", child: "thirdTab" },
                    ]
                }, @memo(tabId: string) => {
                    if (tabId === "firstTab") {
                        FirstTab()
                    } else if (tabId === "secondTab") {
                        SecondTab()
                    } else if (tabId === "thirdTab") {
                        ThirdTab()
                    } else {
                        Text({ text: "WTF?" })
                    }
                })
            }
        }
    }
}

@memo
function FirstTab() {
    Column({ id: "firstTab" }) {
        Text({ text: "Hi! This is first tab" })
        Button({ variant: ButtonVariant.Primary }) {
            Text({ text: "First tab button" })
        }
        Text({ text: "First tab content" })
    }
}

@memo
function SecondTab() {
    Column({ id: "secondTab" }) {
        Text({ text: "Hi! This is second tab" })
        Button({ variant: ButtonVariant.Primary }) {
            Text({ text: "Second tab button" })
        }
        Text({ text: "Second tab content" })
    }
}

@memo
function ThirdTab() {
    Column({ id: "thirdTab" }) {
        Text({ text: "Hi! This is third tab" })
        Button({ variant: ButtonVariant.Primary }) {
            Text({ text: "ThirdTab tab button" })
        }
        Text({ text: "ThirdTab tab content" })
    }
}




@memo
function StyledImage(
    imageText: string,
    variant?: ImageVariant,
    url?: string
) {
    Column({}) {
        if (url !== undefined) {
            // @SuppressWarnings("redundant-non-null-assertion")
            Image({ variant: variant, url: url! })
        } else {
            Image({ variant: variant })
        }
        Text({ text: imageText })
    }
}

@memo
function StyledChoicePicker() {
    Column({}) {
        const chosenChipsValues: DynamicStringList = ["first"]
        ChoicePicker({
            variant: ChoicePickerVariant.MultipleSelection,
            displayStyle: ChoicePickerDisplayStyle.Chips,
            options: [
                {
                    label: "first",
                    value: "first"
                },
                {
                    label: "second",
                    value: "second"
                },
                {
                    label: "third",
                    value: "third"
                },
                {
                    label: "fourth",
                    value: "fourth"
                },
            ],
            value: chosenChipsValues
        })

        Divider({ axis: DividerAxis.Horizontal })

        const chosenCheckboxValues: DynamicStringList = ["first"]
        ChoicePicker({
            variant: ChoicePickerVariant.MutuallyExclusive,
            displayStyle: ChoicePickerDisplayStyle.Checkbox,
            options: [
                {
                    label: "first",
                    value: "first"
                },
                {
                    label: "second",
                    value: "second"
                },
                {
                    label: "third",
                    value: "third"
                },
                {
                    label: "fourth",
                    value: "fourth"
                },
            ],
            value: chosenCheckboxValues
        })
    }
}
