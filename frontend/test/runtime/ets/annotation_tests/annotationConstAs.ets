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

@interface MyAnno {
    a: int
    b: byte
    c: short
    d: int
    e: long
    f: float
    g: double
}

@MyAnno({a: 49, b: 1, c: 99, d: 12, e: 123, f: 99, g: 99})
function main() {
    arktest.assertTrue(true)
}
