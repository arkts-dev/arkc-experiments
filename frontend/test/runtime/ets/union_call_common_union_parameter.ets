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

class First {
    read(key: string | int): int {
        arktest.assertEQ(key, "a");
        return 1;
    }
}
class Second {
    read(key: string | boolean): int {
        arktest.assertEQ(key, "a");
        return 2;
    }
}
function read(x: First | Second, key: string): int {
    return x.read(key);
}

function main(): void {
    arktest.assertEQ(read(new First(), "a"), 1);
    arktest.assertEQ(read(new Second(), "a"), 2);
}
