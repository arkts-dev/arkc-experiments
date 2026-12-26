/**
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

module arkui.incremental.runtime.memo.node

import { memo_intrinsic } from 'arkui.incremental.runtime.annotations';
import { __context } from 'arkui.incremental.runtime.internals';

@memo_intrinsic
export function contextNode<T>(depth: int = 0, label: string = ""): T {
    // The test manager installs the root before rendering.
    // @SuppressWarnings("unchecked-cast")
    return __context().node as T;
}
