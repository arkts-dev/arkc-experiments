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

import { ComponentNode } from "../components/component"
import { Orientation } from "./policy"
import { Span } from "./span"

export interface OrientationHelper {
    getMainSize(node: ComponentNode): float
    getCrossSize(node: ComponentNode): float
    getMainSpan(node: ComponentNode): Span
}

class HorizontalHelper implements OrientationHelper {
    getMainSize(node: ComponentNode): float {
        return node.boxWidth
    }
    getCrossSize(node: ComponentNode): float {
        return node.boxHeight
    }
    getMainSpan(node: ComponentNode): Span {
        const parent = node.parent as ComponentNode | undefined
        return Span.createWithLength(
            (node.localX + (parent?.localX ?? 0)).toInt(),
            node.boxWidth.toInt()
        )
    }
}

class VerticalHelper implements OrientationHelper {
    getMainSize(node: ComponentNode): float {
        return node.boxHeight
    }
    getCrossSize(node: ComponentNode): float {
        return node.boxWidth
    }
    getMainSpan(node: ComponentNode): Span {
        const parent = node.parent as ComponentNode | undefined
        return Span.createWithLength(
            (node.localY + (parent?.localY ?? 0)).toInt(),
            node.boxHeight.toInt()
        )
    }
}

const horizontalHelper = new HorizontalHelper()
const verticalHelper = new VerticalHelper()

export function OrientationSupport(orientation: Orientation): OrientationHelper {
    switch (orientation) {
        case Orientation.Horizontal: return horizontalHelper
        case Orientation.Vertical: return verticalHelper
        default: throw new RangeError("bad orientation")
    }
}
