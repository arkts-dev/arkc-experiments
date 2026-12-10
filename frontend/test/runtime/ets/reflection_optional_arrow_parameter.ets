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

import { Type } from "arkruntime";

class ArrowParameters {
    optional(value: ((arg: int) => boolean) | undefined): int {
        return value === undefined ? 1 : 0;
    }

    static optional(value: ((arg: int) => boolean) | undefined): int {
        return value === undefined ? 1 : 0;
    }

    result(value: (arg: int) => boolean | undefined): boolean | undefined {
        arktest.assertFalse(value === undefined);
        return value(7);
    }
}

function main(): void {
    const receiver = new ArrowParameters();
    const type = Type.from<ArrowParameters>();
    const instanceMethod = type.getInstanceMethod("optional")!;
    const staticMethod = type.getStaticMethod("optional")!;
    arktest.assertEQ(instanceMethod.invoke(receiver, [undefined]), 1);
    arktest.assertEQ(staticMethod.invoke([undefined]), 1);
    arktest.assertEQ(receiver.optional((arg: int): boolean => arg === 7), 0);
    arktest.assertEQ(receiver.result((arg: int): boolean | undefined => undefined), undefined);
    arktest.assertEQ(receiver.result((arg: int): boolean | undefined => arg === 7), true);
}
