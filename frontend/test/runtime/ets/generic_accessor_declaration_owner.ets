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

class GenericAccessorBase<T> {
    get size(): int { return 1; }
}

class GenericAccessorDerived<T> extends GenericAccessorBase<T> {
    override get size(): int { return 2; }
    read(): int { return this.size; }
}

function main(): void {
    let receiver = new GenericAccessorDerived<string>();
    arktest.assertEQ(receiver.read(), 2);
    arktest.assertEQ(receiver.size, 2);
}
