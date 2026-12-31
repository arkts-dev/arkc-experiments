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

import { Assert } from "@koalaui/harness"
import { Style, TextFieldOptions, TextFieldStyle, LazyScrollableListStyle } from "arktsx.ui"

function setWidth(style: Style): void {
    style.width = 18
}

function enableCopy(options: TextFieldOptions): void {
    options.copyable = true
}

export function testStyleLiterals(): void {
    const field: TextFieldStyle = {
        fontSize: 21,
        placeholderText: "hello",
        cursorStyle: { alwaysShow: true }
    }
    const empty: TextFieldStyle = {}
    setWidth(field)
    enableCopy(field)
    Assert.isTrue(field.width === 18, "write through Style")
    Assert.isTrue(field.fontSize === 21, "inherited TextStyle field")
    Assert.isTrue(field.placeholderText === "hello", "property from PlaceholderOptions")
    Assert.isTrue(field.copyable === true, "write to an omitted option through TextFieldOptions")
    Assert.isTrue(field.cursorStyle?.alwaysShow === true, "required field on a nested style")
    Assert.isTrue(empty.width === undefined && empty.copyable === undefined, "independent style storage")

    const list: LazyScrollableListStyle = { lazy: { autoFitCapacity: false } }
    Assert.isTrue(list.lazy.autoFitCapacity === false, "inherited required field")
}
