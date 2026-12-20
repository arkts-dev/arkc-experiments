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

module return_exit_reachability;

let deadEvaluations = 0;
let finalizerRuns = 0;
let operandEvaluations = 0;

function deadInTry(missing: boolean, message: string) {
    try {
        if (missing) {
            return 7;
        }
        // Both guards together make the lambda operand unreachable.
        if (!missing) {
            return 8;
        }
        return (() => {
            const local = message;
            ++deadEvaluations;
            return local;
        })();
    } finally {
        ++finalizerRuns;
    }
}

function deadBare() {
    try {
        return 9;
    } finally {
        ++finalizerRuns;
    }
    return;
}

async function operand(value: int): Promise<int> {
    operandEvaluations += value;
    return value;
}

async function replaced() {
    try {
        return await operand(10);
    } finally {
        arktest.assertEQ(operandEvaluations, 10);
        return "replaced";
    }
    return operand(100);
}

async function main(): Promise<void> {
    const seven: int = deadInTry(true, "first");
    const eight: int = deadInTry(false, "second");
    arktest.assertEQ(seven, 7);
    arktest.assertEQ(eight, 8);
    const nine: int = deadBare();
    arktest.assertEQ(nine, 9);
    const replacement: string = await replaced();
    arktest.assertEQ(replacement, "replaced");
    arktest.assertEQ(deadEvaluations, 0);
    arktest.assertEQ(operandEvaluations, 10);
    arktest.assertEQ(finalizerRuns, 3);
}
