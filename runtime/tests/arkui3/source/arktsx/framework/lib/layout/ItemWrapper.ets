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
import { NodeAttach } from "arkui.incremental.runtime"
import { ComponentNode, UseStyle } from "../components/component"
import { UseBoxLayout } from "./box"
import { ComponentType } from "../components/types"
import type { Style } from "../components/style"

/** @internal */
@memo()
export function ItemWrapper(
    style: Style | undefined,
    content?: () => void
): void {
    NodeAttach(() => new ItemWrapperNode(), () => {
        // @SuppressWarnings("implicit-truthiness")
        if (style) UseStyle(style)
        UseBoxLayout()
        content?.()
    })
}

class ItemWrapperNode extends ComponentNode {
    constructor() {
        super(ComponentType.ItemWrapperNode)
    }
}
