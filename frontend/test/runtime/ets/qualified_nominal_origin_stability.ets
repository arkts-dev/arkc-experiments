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

namespace NominalOriginScope {
    export class NominalOrigin {
        value(): string { return "root"; }
        keys(key: keyof NominalOrigin): string { return key; }
    }
}

class NominalOrigin extends NominalOriginScope.NominalOrigin {
    override value(): string { return "derived"; }
}

function main(): void {
    let derived = new NominalOrigin();
    let base: NominalOriginScope.NominalOrigin = derived;
    arktest.assertEQ(base.value(), "derived");
    arktest.assertEQ(base.keys("value"), "value");
    arktest.assertEQ(base.keys("keys"), "keys");
}
