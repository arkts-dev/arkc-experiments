/**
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

class RejectedTag {}

function choose(callback: (value: string | null) => string, tag: RejectedTag): string {
    return callback(null);
}

function choose(callback: (value: string | null) => string, tag: string): string {
    return callback(tag);
}

function main(): void {
    // The earlier tag mismatch must not change the accepted callback or its guard.
    let guarded = choose(value => {
        if (value != null) {
            return value.substring(1);
        }
        return 'null';
    }, 'before');
    arktest.assertEQ(guarded, 'efore');
    // A nested closure owns its own return list.
    let nested = choose(value => {
        let inner = (): string => { return 'inner'; };
        return inner();
    }, 'before');
    arktest.assertEQ(nested, 'inner');
    let plain: () => string = () => { return 'plain'; };
    arktest.assertEQ(plain(), 'plain');
    let preferred: ((value: int) => int) | ((value: string) => string) =
        (value: string) => { return value.substring(1); };
    let selected = preferred as (value: string) => string;
    arktest.assertEQ(selected('before'), 'efore');
}
