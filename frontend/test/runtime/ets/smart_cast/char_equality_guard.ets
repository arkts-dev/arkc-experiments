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

function match(x: Any): char {
    if (x == c'a') { return x; }
    return c'-';
}

function saved(x: char | int): char {
    const letter = c'a' === x;
    return letter ? x : c'-';
}

function main() {
    arktest.assertEQ(match(c'a'), c'a');
    arktest.assertEQ(match(97), c'-');
    arktest.assertEQ(saved(c'a'), c'a');
    arktest.assertEQ(saved(97), c'-');
}
