/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

import { Color4f } from "../generated/Color4f"

export namespace Color4fExt {
    export function makeFromColor(c: int): Color4f { 
        return new Color4f(
            (((c >> 16) & 0xFF) / 255.0).toFloat(),
            (((c >> 8) & 0xFF) / 255.0).toFloat(),
            (((c >> 0) & 0xFF) / 255.0).toFloat(),
            (((c >> 24) & 0xFF) / 255.0).toFloat()
        )
    }
}
