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

function first(values: Array<string | undefined>): string {
    for (const x of values) {
        const present = x !== undefined;
        if (present) { return x; }
    }
    return "absent";
}

function skipMissing(values: Array<string | undefined>, visits: int[]): string {
    for (const x of values) {
        const present = x !== undefined;
        try {
            if (!present) { continue; }
            return x;
        } finally {
            visits[0]++;
        }
    }
    return "absent";
}

function main() {
    arktest.assertEQ(first([undefined, "v"]), "v");
    arktest.assertEQ(first([undefined]), "absent");
    const visits: int[] = [0];
    arktest.assertEQ(skipMissing([undefined, "v"], visits), "v");
    arktest.assertEQ(visits[0], 2);
}
