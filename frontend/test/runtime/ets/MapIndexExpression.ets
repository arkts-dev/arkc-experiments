/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

function main() {
    let x : Map<number, string> = {
        1:"hello",
        2:"hello2",
        3:"world",
    };
    arktest.assertEQ(x.get(1), "hello")
    arktest.assertEQ(x.get(2), "hello2")
    arktest.assertEQ(x.get(3), "world")

    x.set(1, "newHello");
    arktest.assertEQ(x.get(1), "newHello")
}
