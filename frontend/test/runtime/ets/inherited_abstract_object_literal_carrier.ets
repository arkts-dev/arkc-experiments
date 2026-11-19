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


export abstract class AbstractRoot {
    abstract value(): int;
}
// Exported abstract descendants must not receive a field-only carrier while an
// inherited method is missing, even though their own body is empty.
export abstract class AbstractChild extends AbstractRoot {}
export abstract class ImplementedChild extends AbstractRoot {
    value(): int { return 17; }
}
function main(): void {
    const implemented: ImplementedChild = {};
    arktest.assertEQ(implemented.value(), 17);
}
