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

function checkNestedContext(value: string | null): int {
    if (value === null) {
        return 0;
    }
    // Stored closures narrow captured values independently; each guard restores its enclosing context.
    const outer = (): int => {
        if (value === null) {
            return 0;
        }
        const inner = (): int => {
            if (value === null) {
                return 0;
            }
            return value.length;
        };
        arktest.assertEQ(value.length, inner());
        return inner();
    };
    arktest.assertEQ(value.length, outer());
    return value.length;
}

function checkTestContext(value: string | null): int {
    // Checking the arrow must preserve the left operand's conditional facts.
    if (value !== null && (() => true)()) {
        return value.length;
    }
    return 0;
}

class NestedInitializer {
    reader: () => int = () => {
        let value: string | null = 'field';
        const inner = (): int => value === null ? 0 : value.length;
        return inner();
    };
}

function main(): void {
    arktest.assertEQ(checkNestedContext('saved'), 5);
    arktest.assertEQ(checkNestedContext(null), 0);
    arktest.assertEQ(new NestedInitializer().reader(), 5);
    arktest.assertEQ(checkTestContext('condition'), 9);
    arktest.assertEQ(checkTestContext(null), 0);
}
