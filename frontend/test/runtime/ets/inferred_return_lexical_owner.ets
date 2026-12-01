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

class CallerFirst {
    read(value: OwnerAfter) { return value.get(); }
}

class OwnerAfter {
    private value: int = 7;
    get() { return this.value; }
}

class OwnerBefore {
    private value: int = 8;
    get() { return this.value; }
}

class CallerLast {
    read(value: OwnerBefore) { return value.get(); }
}

function main(): void {
    arktest.assertEQ(new CallerFirst().read(new OwnerAfter()), 7);
    arktest.assertEQ(new CallerLast().read(new OwnerBefore()), 8);
}
