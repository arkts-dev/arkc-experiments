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

function choose(value: Int | Long): int {
    return 1;
}

function choose(value: short): int {
    return 2;
}

function fromShort(value: short): int {
    return choose(value);
}

function fromInt(value: int): int {
    return choose(value);
}

function main(): void {
    arktest.assertEQ(fromShort(1 as short), 2);
    arktest.assertEQ(fromInt(1), 1);
}
