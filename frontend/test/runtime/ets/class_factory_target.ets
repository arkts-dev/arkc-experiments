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
/*---
files: ['./class_factory/generic.ets']
---*/

import { Factory as Generic } from './class_factory/generic';

namespace Widgets {
    export class Base {
        static $_instantiate<T extends Base>(make: () => T): T { return make(); }
        name(): string { return "base"; }
    }
    export class Item extends Base {
        override name(): string { return "derived"; }
    }
}
class Item {
    name(): string { return "unrelated"; }
}
type IntGeneric = Generic<int>;

function main(): void {
    const qualified: Widgets.Item = Widgets.Item();
    arktest.assertEQ(qualified.name(), "derived");
    const direct: Generic<string> = Generic();
    const byAlias: Generic<int> = IntGeneric();
    arktest.assertEQ(direct.name(), "generic");
    arktest.assertEQ(byAlias.name(), "generic");
}
