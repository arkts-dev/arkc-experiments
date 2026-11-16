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

enum First { A }
enum Second { B }
enum Named { C = "c" }

function choose(left: boolean) {
    if (left) {
        return First.A;
    }
    return Second.B;
}

function main() {
    const first = choose(true);
    const second = choose(false);
    arktest.assertTrue(first instanceof First);
    arktest.assertTrue(second instanceof Second);
    const callback = (left: boolean) => {
        if (left) {
            return First.A;
        }
        return Named.C;
    };
    arktest.assertTrue(callback(true) instanceof First);
    arktest.assertTrue(callback(false) instanceof Named);
}
