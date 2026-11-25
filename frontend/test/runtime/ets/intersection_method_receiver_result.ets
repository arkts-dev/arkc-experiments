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

interface ReceiverFirst {
    self(): this
    first(): int
}
interface ReceiverSecond {
    self(): this
    second(): int
}
class ReceiverBoth implements ReceiverFirst, ReceiverSecond {
    self(): this { return this; }
    first(): int { return 2; }
    second(): int { return 3; }
}
function read<T extends ReceiverFirst>(value: T): int {
    if (value instanceof ReceiverSecond) {
        const bound = value.self;
        const result = bound();
        return result.first() + result.second();
    }
    return 0;
}
function main() { arktest.assertEQ(read(new ReceiverBoth()), 5); }
