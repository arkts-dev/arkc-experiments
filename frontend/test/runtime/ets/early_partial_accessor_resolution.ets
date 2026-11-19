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

interface EarlyPartialContract {
    value: int | undefined;
}
class EarlyPartialAccessor implements EarlyPartialContract {
    storage: int | undefined;
    get value(): int | undefined { return this.storage; }
    set value(value: int | undefined) { this.storage = value; }
}
function main(): void {
    let value: Partial<EarlyPartialAccessor> = {value: 3};
    arktest.assertEQ(value.value, 3);
    value.value = 9;
    arktest.assertEQ(value.value, 9);
}
