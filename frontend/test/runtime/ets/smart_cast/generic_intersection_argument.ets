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

interface HasAlpha { alpha(): int; }
interface HasBeta { beta(): int; }

class Both implements HasAlpha, HasBeta {
    alpha(): int { return 1; }
    beta(): int { return 2; }
}

function wrap<T>(x: T): () => T { return (): T => x; }

function read(x: HasAlpha): int {
    if (x instanceof HasBeta) {
        const captured = wrap(x)();
        return captured.alpha() + captured.beta();
    }
    return 0;
}

function main() {
    arktest.assertEQ(read(new Both()), 3);
}
